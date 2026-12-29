import AVFoundation
import Speech

/// O que o app precisa de um reconhecimento da Apple, antigo ou novo.
@MainActor
protocol AppleRecognizer: AnyObject {
    /// Texto da fala atual, cada vez que muda.
    var onText: (@MainActor (String) -> Void)? { get set }
    var words: [String] { get set }
    var isRunning: Bool { get }
    /// Recebe o áudio direto do microfone, na thread de áudio.
    var receiver: @Sendable (AVAudioPCMBuffer) -> Void { get }

    func start()
    func stop()
    func beginUtterance()
    /// Descarta o rascunho da fala atual sem encerrar falas anteriores da fila.
    func discardCurrentUtterance()
}

/// Um reconhecimento bom o bastante para dispensar o Whisper.
@MainActor
protocol FinalRecognizer: AppleRecognizer {
    /// Fecha a fala atual e abre a próxima. O texto sai em `finalText(of:)`.
    func handOverUtterance() -> Int?
    func finalText(of id: Int) async -> String
}

#if compiler(>=6.2)
/// Motor novo da Apple, do iOS 26. Ouve sem parar numa sessão só, o que ajuda
/// em conversas longas e som distante. Tudo no próprio iPhone.
@available(iOS 26, *)
@MainActor
final class NewAppleTranscriber: FinalRecognizer {
    struct NotSupported: LocalizedError {
        var errorDescription: String? { "O motor novo da Apple não oferece português neste iPhone." }
    }

    /// O app usa só o SpeechTranscriber. O outro fica para o teste no Mac.
    /// Ajustes do motor, trocados só pelo teste em Tests/Apple.
    struct Tuning {
        /// A versão de ditado perdeu frases inteiras no teste, então o app não a usa.
        var allowsDictation = false
        var isFarField = true
        var finalizesOften = true
        /// Pede as últimas palavras assim que a fala termina.
        var forcesEnd = true
        var log: ((String) -> Void)?
    }

    private let tuning: Tuning

    fileprivate enum Kind {
        case speech(Locale), dictation(Locale)
    }

    var onText: (@MainActor (String) -> Void)?
    var words: [String] = []
    private(set) var isRunning = false
    /// Qual motor foi escolhido, para o relatório do teste.
    private(set) var detail = ""

    private let input = AnalyzerFeed()
    private var kind: Kind?
    private var format: AVAudioFormat?
    private var session: Session?
    private var closing: [Int: Session] = [:]
    private var nextID = 0
    private var startedAt = Date()
    private var quickFailures = 0

    init(tuning: Tuning = Tuning()) {
        self.tuning = tuning
    }

    var receiver: @Sendable (AVAudioPCMBuffer) -> Void {
        let input = input
        return { input.append($0) }
    }

    /// Escolhe o motor e baixa o português, se o iPhone ainda não tiver.
    func prepare(onDownload: @escaping @MainActor (Double) -> Void) async throws {
        guard format == nil else { return }
        let portuguese = Locale(identifier: "pt-BR")
        let chosen: Kind
        if SpeechTranscriber.isAvailable, let locale = await SpeechTranscriber.supportedLocale(equivalentTo: portuguese) {
            chosen = .speech(locale)
            detail = "SpeechTranscriber, \(locale.identifier)"
        } else if tuning.allowsDictation, let locale = await DictationTranscriber.supportedLocale(equivalentTo: portuguese) {
            chosen = .dictation(locale)
            detail = "DictationTranscriber, \(locale.identifier)"
        } else {
            throw NotSupported()
        }
        let module = Session.Module(chosen, tuning: tuning).any
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [module]) {
            let progress = request.progress
            let watching = Task { @MainActor in
                while !Task.isCancelled {
                    onDownload(progress.fractionCompleted)
                    try? await Task.sleep(for: .milliseconds(300))
                }
            }
            defer { watching.cancel() }
            try await request.downloadAndInstall()
        }
        guard let best = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [module]) else { throw NotSupported() }
        kind = chosen
        format = best
    }

    func start() {
        quickFailures = 0
        open()
    }

    func stop() {
        isRunning = false
        input.replace(with: nil, format: nil)
        session?.finish() // as falas já fechadas ainda recebem as últimas palavras
        session = nil
    }

    /// Não corta nada: quem separa as falas é `handOverUtterance`.
    func beginUtterance() {}

    func handOverUtterance() -> Int? {
        guard isRunning, let session else { return nil }
        nextID += 1
        closing[nextID] = session
        session.cut(id: nextID, at: input.seconds)
        return nextID
    }

    func discardCurrentUtterance() {
        guard isRunning, let session else { return }
        session.discardCurrent(upTo: input.seconds)
    }

    func finalText(of id: Int) async -> String {
        guard let session = closing[id] else { return "" }
        let limit = Date(timeIntervalSinceNow: 3)
        while !session.hasEnded(id), Date() < limit { try? await Task.sleep(for: .milliseconds(50)) }
        closing[id] = nil
        return session.take(id)
    }

    private func open() {
        guard let kind, let format else { return }
        let (stream, continuation) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let new = Session(kind: kind, words: words, tuning: tuning)
        new.onText = { [weak self, weak new] text in
            guard let self, self.isRunning, self.session === new else { return }
            self.onText?(text)
        }
        new.onFailure = { [weak self, weak new] in
            guard let self, self.isRunning, self.session === new else { return }
            self.reopen()
        }
        session = new
        startedAt = Date()
        isRunning = true
        input.replace(with: continuation, format: format)
        new.start(stream)
    }

    private func reopen() {
        quickFailures = Date().timeIntervalSince(startedAt) < 2 ? quickFailures + 1 : 0
        if quickFailures >= 3 { stop() } else { open() }
    }
}

/// Uma escuta contínua, do microfone ligado até desligado.
@available(iOS 26, *)
@MainActor
private final class Session {
    enum Module {
        case speech(SpeechTranscriber), dictation(DictationTranscriber)

        init(_ kind: NewAppleTranscriber.Kind, tuning: NewAppleTranscriber.Tuning) {
            switch kind {
            case .speech(let locale):
                self = .speech(SpeechTranscriber(
                    locale: locale, transcriptionOptions: [],
                    reportingOptions: [.volatileResults, .fastResults], attributeOptions: []
                ))
            case .dictation(let locale):
                self = .dictation(DictationTranscriber(
                    locale: locale, contentHints: tuning.isFarField ? [.farField] : [], transcriptionOptions: [.punctuation],
                    reportingOptions: tuning.finalizesOften ? [.volatileResults, .frequentFinalization] : [.volatileResults],
                    attributeOptions: []
                ))
            }
        }

        var any: any SpeechModule {
            switch self {
            case .speech(let module): module
            case .dictation(let module): module
            }
        }
    }

    /// Texto de uma fala. A última ainda está aberta e não tem fim.
    private struct Piece {
        var id: Int?
        var end = Double.infinity
        var final = ""
        /// Palpite que ainda pode mudar.
        var draft = ""
        var hasEnded = false

        var text: String {
            [final, draft].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }.joined(separator: " ")
        }
    }

    var onText: ((String) -> Void)?
    var onFailure: (() -> Void)?

    private let module: Module
    private let analyzer: SpeechAnalyzer
    private let words: [String]
    private let tuning: NewAppleTranscriber.Tuning
    private var pieces = [Piece()]
    /// Até aqui o texto já foi entregue. Resultado atrasado não entra na próxima fala.
    private var takenUntil = 0.0
    private var starting: Task<Void, Never>?

    init(kind: NewAppleTranscriber.Kind, words: [String], tuning: NewAppleTranscriber.Tuning) {
        module = Module(kind, tuning: tuning)
        analyzer = SpeechAnalyzer(
            modules: [module.any],
            options: SpeechAnalyzer.Options(priority: .userInitiated, modelRetention: .processLifetime)
        )
        self.words = words
        self.tuning = tuning
    }

    func start(_ stream: AsyncStream<AnalyzerInput>) {
        Task { await readResults() }
        starting = Task {
            do {
                if !words.isEmpty {
                    let context = AnalysisContext()
                    context.contextualStrings[.general] = words
                    try await analyzer.setContext(context)
                }
                try await analyzer.start(inputSequence: stream)
            } catch {
                end(hasFailed: true)
            }
        }
    }

    /// Fecha a fala e pede ao motor que decida logo as últimas palavras.
    func cut(id: Int, at seconds: Double) {
        pieces[pieces.count - 1].id = id
        pieces[pieces.count - 1].end = seconds
        pieces.append(Piece())
        tuning.log?("corte em \(seconds)")
        Task {
            await starting?.value
            if tuning.forcesEnd { try? await analyzer.finalize(through: CMTime(seconds: seconds, preferredTimescale: 16_000)) }
            // O resultado chega por outro caminho, um instante depois.
            try? await Task.sleep(for: .milliseconds(150))
            if let index = pieces.firstIndex(where: { $0.id == id }) { pieces[index].hasEnded = true }
        }
    }

    /// Descarta apenas a fala aberta agora, preservando as que já estão na fila.
    func discardCurrent(upTo seconds: Double) {
        pieces[pieces.count - 1].end = seconds
        pieces[pieces.count - 1].hasEnded = true
        pieces.append(Piece())
    }

    func finish() {
        Task {
            await starting?.value
            try? await analyzer.finalizeAndFinishThroughEndOfInput()
        }
    }

    func hasEnded(_ id: Int) -> Bool { pieces.first { $0.id == id }?.hasEnded ?? true }

    func take(_ id: Int) -> String {
        guard let index = pieces.firstIndex(where: { $0.id == id }) else { return "" }
        let piece = pieces.remove(at: index)
        takenUntil = max(takenUntil, piece.end)
        pieces.removeAll { $0.id == nil && $0.hasEnded && $0.end <= takenUntil }
        return piece.text
    }

    private func readResults() async {
        do {
            switch module {
            case .speech(let transcriber):
                for try await result in transcriber.results {
                    receive(String(result.text.characters), isFinal: result.isFinal, in: result.range)
                }
            case .dictation(let transcriber):
                for try await result in transcriber.results {
                    receive(String(result.text.characters), isFinal: result.isFinal, in: result.range)
                }
            }
            end(hasFailed: false)
        } catch {
            end(hasFailed: true)
        }
    }

    private func receive(_ text: String, isFinal: Bool, in range: CMTimeRange) {
        guard range.isValid, range.start.isNumeric, range.end.isNumeric else { return }
        // O trecho pode começar um pouco antes do corte, então vale o meio dele.
        let middle = (range.start.seconds + range.end.seconds) / 2
        tuning.log?("\(isFinal ? "FINAL" : "palpite") \(range.start.seconds) a \(range.end.seconds): \(text)")
        guard middle >= takenUntil, let index = pieces.firstIndex(where: { middle < $0.end }) else { return }
        if isFinal {
            pieces[index].final += " " + text.trimmingCharacters(in: .whitespacesAndNewlines)
            pieces[index].draft = ""
        } else {
            pieces[index].draft = text
        }
        if index == pieces.count - 1 { onText?(pieces[index].text) }
    }

    private func end(hasFailed: Bool) {
        for index in pieces.indices { pieces[index].hasEnded = true }
        if hasFailed { onFailure?() }
    }
}

/// Converte o áudio para o formato do motor e entrega, com trava entre as threads.
@available(iOS 26, *)
private final class AnalyzerFeed: @unchecked Sendable {
    private let lock = NSLock()
    private var output: AsyncStream<AnalyzerInput>.Continuation?
    private var format: AVAudioFormat?
    private var converter: AVAudioConverter?
    private var frames = 0.0

    /// Quanto áudio já foi entregue nesta sessão.
    var seconds: Double {
        lock.withLock { format.map { frames / $0.sampleRate } ?? 0 }
    }

    func replace(with new: AsyncStream<AnalyzerInput>.Continuation?, format newFormat: AVAudioFormat?) {
        lock.withLock {
            output?.finish()
            output = new
            format = newFormat
            converter = nil
            frames = 0
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            guard let output, let format else { return }
            if converter?.inputFormat != buffer.format {
                converter = AVAudioConverter(from: buffer.format, to: format)
                converter?.primeMethod = .none // sem atraso no relógio do áudio
            }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 64
            guard let converter, let converted = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            var wasDelivered = false
            converter.convert(to: converted, error: nil) { _, status in
                status.pointee = wasDelivered ? .noDataNow : .haveData
                defer { wasDelivered = true }
                return wasDelivered ? nil : buffer
            }
            guard converted.frameLength > 0 else { return }
            frames += Double(converted.frameLength)
            output.yield(AnalyzerInput(buffer: converted))
        }
    }
}
#endif
