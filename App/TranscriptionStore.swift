import AVFoundation
import Observation
import UIKit

@MainActor
@Observable
final class TranscriptionStore {
    enum Phase: Equatable {
        case downloading(Double)
        case preparing
        case ready
        case listening
        case failed(String)
    }

    private(set) var phase: Phase = .preparing
    private(set) var lines: [TranscriptLine] = []
    /// Rascunho da fala em andamento.
    private(set) var partial = ""
    /// Rascunhos das falas que o Whisper ainda está corrigindo, em ordem.
    private(set) var drafts: [String] = []
    /// Tudo que já dá para ler, mas ainda pode mudar.
    var liveText: String { (drafts + [partial]).filter { !$0.isEmpty }.joined(separator: "\n") }
    /// As palavras aparecem na hora, pelo reconhecimento do iPhone.
    private(set) var isInstant = false
    private(set) var isHearingVoice = false
    /// Há fala já ouvida que ainda está virando texto.
    private(set) var isWriting = false
    /// Está ouvindo, mas faz tempo que não aparece voz.
    private(set) var isQuiet = false
    /// Volume real do microfone, de 0 a 1.
    private(set) var level = 0.0
    /// Aviso visível quando a escuta para sem a pessoa pedir.
    var notice: String?
    private(set) var needsMicrophonePermission = false
    /// A pessoa pausou de propósito. Fora isso, o app ouve sempre.
    private(set) var isMuted = false
    /// Vibra quando alguém volta a falar.
    @ObservationIgnored var vibrates = true

    /// O iPhone está lendo um texto em voz alta, então o microfone espera.
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var startFailed = false
    @ObservationIgnored private var engine: SpeechEngine?
    @ObservationIgnored private var loadedModel: SpeechModel?
    @ObservationIgnored private let microphone = MicrophoneCapture()
    @ObservationIgnored private let live = LiveTranscriber()
    @ObservationIgnored private var segmenter = SpeechSegmenter()
    @ObservationIgnored private var queue: [[Float]] = []
    @ObservationIgnored private var lastPartialCount = 0
    @ObservationIgnored private var utterance = 0
    @ObservationIgnored private var lastVoice = Date.distantPast
    @ObservationIgnored private var quietSince = Date()
    @ObservationIgnored private var listenTask: Task<Void, Never>?
    @ObservationIgnored private var workerTask: Task<Void, Never>?

    init() {
        #if DEBUG
        if let demo = Self.demo {
            showDemo(demo)
            return
        }
        #endif
        lines = Self.readSavedLines()
        removeExpired()
        microphone.onBuffer = live.receiver
        live.onText = { [weak self] text in
            guard let self, self.phase == .listening else { return }
            self.partial = text
        }
        microphone.onInterruption = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.phase == .listening else { return }
                self.pause()
                self.notice = "Outro app usou o microfone. A escuta volta sozinha quando ele for liberado."
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    // MARK: Modelo

    func load(_ model: SpeechModel) async {
        #if DEBUG
        if Self.demo != nil { return }
        #endif
        guard loadedModel != model else { return }
        if phase == .listening { pause() }
        loadedModel = model
        // Libera o modelo anterior antes de carregar outro, para caber na memória.
        phase = .preparing
        await workerTask?.value
        guard loadedModel == model else { return }
        engine = nil
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }

        do {
            let newEngine = try await SpeechEngine.load(
                model,
                onDownload: { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, self.engine == nil, self.loadedModel == model else { return }
                        if case .downloading(let current) = self.phase, current > fraction { return }
                        self.phase = .downloading(fraction)
                    }
                },
                onPrepare: {
                    Task { @MainActor [weak self] in
                        guard let self, self.engine == nil, self.loadedModel == model else { return }
                        self.phase = .preparing
                    }
                }
            )
            guard loadedModel == model else { return }
            engine = newEngine
            phase = .ready
        } catch {
            guard loadedModel == model else { return }
            loadedModel = nil
            phase = .failed("Não foi possível preparar o modelo. Confira a internet e o espaço livre no iPhone.\n\n\(error.localizedDescription)")
        }
    }

    // MARK: Escuta

    /// Mantém o microfone ligado enquanto o app está aberto: ao abrir, ao
    /// voltar para o app e depois de uma ligação, sem precisar de toque.
    func keepListening() async {
        while !Task.isCancelled {
            startIfPossible()
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Pede o microfone logo na abertura, para já ouvir quando o modelo ficar pronto.
    func requestMicrophone() async {
        #if DEBUG
        if Self.demo != nil { return }
        #endif
        guard await !AVAudioApplication.requestRecordPermission() else {
            await LiveTranscriber.requestPermission()
            return
        }
        needsMicrophonePermission = true
        notice = "O app precisa do microfone. Libere em Ajustes > Transcreve > Microfone."
    }

    func mute() {
        isMuted = true
        pause()
    }

    func unmute() {
        isMuted = false
        startIfPossible()
    }

    /// Desliga o microfone durante a leitura em voz alta.
    func suspend() {
        isSuspended = true
        pause()
    }

    func resume() {
        isSuspended = false
        startIfPossible()
    }

    private func startIfPossible() {
        guard phase == .ready, engine != nil, !isMuted, !isSuspended,
              UIApplication.shared.applicationState == .active,
              AVAudioApplication.shared.recordPermission == .granted
        else { return }

        do {
            segmenter = SpeechSegmenter()
            _ = microphone.drain()
            live.start()
            try microphone.start()
        } catch {
            live.stop()
            // Tenta de novo sozinho; avisa só na primeira falha.
            if !startFailed { notice = "O microfone está ocupado. A escuta começa sozinha quando ele for liberado." }
            startFailed = true
            return
        }

        isInstant = live.isRunning
        startFailed = false
        needsMicrophonePermission = false
        notice = nil
        quietSince = Date()
        phase = .listening
        UIApplication.shared.isIdleTimerDisabled = true
        lastPartialCount = 0
        listenTask = Task { [weak self] in
            while !Task.isCancelled {
                self?.collectAudio()
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        startWorker()
    }

    func pause() {
        guard phase == .listening else { return }
        listenTask?.cancel()
        listenTask = nil
        microphone.stop()
        handle(segmenter.push(microphone.drain()), vibrates: false)
        handle(segmenter.flush(), vibrates: false)
        live.stop()
        keepLeftoverDraft()
        if isHearingVoice { isHearingVoice = false }
        isQuiet = false
        level = 0
        phase = .ready // o que já foi falado ainda termina de ser transcrito
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func clear() {
        lines = []
        partial = ""
        drafts = drafts.map { _ in "" }
        save()
    }

    /// Apaga as falas com mais de 48 horas.
    func removeExpired() {
        let now = Date()
        guard lines.contains(where: { $0.isExpired(at: now) }) else { return }
        lines.removeAll { $0.isExpired(at: now) }
        save()
    }

    private func collectAudio() {
        let samples = microphone.drain()
        updateLevel(samples)
        handle(segmenter.push(samples), vibrates: vibrates)
        let now = Date()
        if segmenter.isSpeaking {
            lastVoice = now
            quietSince = now
        }
        // Só avisa a tela quando muda, para não redesenhar à toa.
        if isHearingVoice != segmenter.isSpeaking { isHearingVoice = segmenter.isSpeaking }
        if isInstant != live.isRunning { isInstant = live.isRunning }
        let quiet = now.timeIntervalSince(quietSince) > 15
        if isQuiet != quiet { isQuiet = quiet }
    }

    /// Sobe na hora e desce aos poucos, para o olho acompanhar.
    private func updateLevel(_ samples: [Float]) {
        let loudness = samples.isEmpty ? 0 : (Double(SpeechSegmenter.decibels(samples)) + 55) / 40
        level = max(min(loudness, 1), level * 0.7, 0)
    }

    private func handle(_ events: [SpeechSegmenter.Event], vibrates: Bool) {
        for event in events {
            switch event {
            case .started:
                // O rascunho que já estava na tela é de uma fala anterior, baixinha.
                if live.isRunning, !partial.isEmpty {
                    keepLeftoverDraft()
                    live.beginUtterance()
                }
                // Avisa pelo tato quando alguém volta a falar após 5 s de silêncio.
                if vibrates, Date().timeIntervalSince(lastVoice) > 5 {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                }
            case .finished(let samples):
                queue.append(samples)
                drafts.append(partial)
                partial = ""
                live.beginUtterance()
                isWriting = true
                utterance += 1
                lastPartialCount = 0
            }
        }
    }

    // MARK: Transcrição

    /// Uma transcrição por vez. Falas completas têm prioridade sobre a prévia.
    private func startWorker() {
        guard workerTask == nil else { return }
        workerTask = Task { [weak self] in
            while let self, self.phase == .listening || !self.queue.isEmpty {
                if !self.queue.isEmpty {
                    await self.transcribeNext()
                } else if !self.live.isRunning, self.segmenter.isSpeaking,
                          self.segmenter.current.count - self.lastPartialCount >= SpeechSegmenter.sampleRate {
                    await self.transcribePartial()
                } else {
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            self?.workerTask = nil
        }
    }

    /// O Whisper gasta quase o mesmo tempo com 2 ou com 25 segundos de áudio.
    /// Se as falas acumularam, junta várias numa vez só para alcançar a conversa.
    private func transcribeNext() async {
        let count = SpeechSegmenter.batchCount(of: queue.map(\.count))
        let samples = queue.prefix(count).flatMap { $0 }
        queue.removeFirst(count)
        await transcribeFinal(samples, utterances: count)
    }

    private func transcribeFinal(_ samples: [Float], utterances: Int) async {
        var output: SpeechEngine.Output?
        var hasFailed = false
        if !samples.isEmpty, let engine {
            do {
                // Com fila, não gasta tempo tentando de novo um trecho difícil.
                output = try await engine.transcribe(samples, retries: queue.isEmpty)
            } catch {
                hasFailed = true
            }
        }
        // Troca o rascunho pelo texto final de uma vez, sem piscar.
        let draft = drafts.prefix(utterances).filter { !$0.isEmpty }.joined(separator: " ")
        drafts.removeFirst(min(utterances, drafts.count))
        isWriting = !queue.isEmpty
        if let output, !output.text.isEmpty {
            lines.append(TranscriptLine(text: output.text, isUncertain: output.isUncertain))
        } else if !draft.isEmpty {
            // Nunca some com algo que a pessoa já leu na tela.
            lines.append(TranscriptLine(text: draft, isUncertain: true))
        } else if hasFailed {
            // Nem perde uma fala em silêncio: mostra que algo foi dito.
            lines.append(TranscriptLine(text: "[fala não transcrita]", isUncertain: true))
        } else {
            return
        }
        save()
    }

    /// Fala baixa demais para o detector, mas que o iPhone entendeu.
    private func keepLeftoverDraft() {
        guard !partial.isEmpty else { return }
        queue.append([])
        drafts.append(partial)
        partial = ""
        isWriting = true
        startWorker()
    }

    private func transcribePartial() async {
        guard let engine else { return }
        let samples = segmenter.current
        let current = utterance
        lastPartialCount = samples.count
        guard let output = try? await engine.transcribe(samples, retries: false) else { return }
        guard !output.text.isEmpty else { return }
        if utterance == current {
            partial = output.text
        } else if utterance == current + 1, !drafts.isEmpty {
            // A fala terminou nesse meio tempo: vira o rascunho dela.
            drafts[drafts.count - 1] = output.text
        }
    }

    // MARK: Conversa salva só neste iPhone

    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "conversa.json")
    }

    private static func readSavedLines() -> [TranscriptLine] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([TranscriptLine].self, from: data)) ?? []
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: Self.fileURL, options: [.atomic, .completeFileProtection])
    }

    // MARK: Telas de exemplo

    #if DEBUG
    /// Abre uma tela pronta, sem microfone nem modelo, para fotografar no
    /// simulador. Uso: argumento de abertura `-tela ouvindo`.
    static let demo = UserDefaults.standard.string(forKey: "tela")

    private func showDemo(_ name: String) {
        phase = .ready
        switch name {
        case "baixando":
            phase = .downloading(0.42)
        case "ligando":
            break
        case "desligado":
            isMuted = true
        case "sem-permissao":
            needsMicrophonePermission = true
            notice = "O app precisa do microfone. Libere em Ajustes > Transcreve > Microfone."
        case "esperando":
            phase = .listening
            level = 0.15
        case "pensando":
            phase = .listening
            level = 0.7
            isHearingVoice = true
        default:
            lines = ["Oi, tudo bem com você?", "A consulta ficou marcada para quinta às duas.", "Fica na rua Aurora."]
                .enumerated()
                .map { TranscriptLine(text: $1, isUncertain: $0 == 2) }
            isInstant = true
            isMuted = name == "pausado"
            guard name == "ouvindo" || name.hasPrefix("responder") else { break }
            phase = .listening
            level = 0.9
            isHearingVoice = true
            partial = "Você quer que eu vá junto"
        }
    }
    #endif
}
