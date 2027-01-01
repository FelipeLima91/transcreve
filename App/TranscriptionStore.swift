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
    /// Falas anteriores (dentro das 48h) ocultas ao reabrir até a pessoa deslizar.
    private(set) var hiddenCount = 0
    /// Falas mostradas agora na tela principal.
    var visibleLines: [TranscriptLine] {
        hiddenCount > 0 ? Array(lines.dropFirst(hiddenCount)) : lines
    }
    var hasHiddenHistory: Bool { hiddenCount > 0 && !lines.isEmpty }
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
    /// Tempos medidos desde que o modelo abriu.
    private(set) var speed = SpeedMeter()
    /// Avisa quando o iPhone está quente ou não acompanha a conversa.
    private(set) var load = PhoneLoad.normal
    /// Som que não é voz, como "música", mostrado no topo por alguns segundos.
    private(set) var soundName: String?
    @ObservationIgnored private var soundNameUntil = Date.distantPast
    /// Volume real do microfone, de 0 a 1.
    private(set) var level = 0.0
    @ObservationIgnored private var smoothLevel = 0.0
    /// Aviso visível quando a escuta para sem a pessoa pedir.
    var notice: String?
    private(set) var needsMicrophonePermission = false
    /// A pessoa pausou de propósito. Fora isso, o app ouve sempre.
    private(set) var isMuted = false
    /// Vibra quando alguém volta a falar.
    @ObservationIgnored var vibrates = true

    /// Descarta trechos que são só barulho.
    @ObservationIgnored var ignoresNoise = true
    /// Palavras e correções da pessoa. Valem para as próximas falas.
    var vocabulary = Vocabulary() {
        didSet {
            guard vocabulary != oldValue else { return }
            classic.words = vocabulary.words
            modern?.words = vocabulary.words
            if let data = try? JSONEncoder().encode(vocabulary) {
                UserDefaults.standard.set(data, forKey: Self.vocabularyKey)
            }
        }
    }

    /// Uma fala que espera o texto final. As datas servem só para medir.
    private struct PendingUtterance {
        var samples: [Float]
        /// Começo da voz, se nenhuma palavra dela apareceu ainda.
        var voiceStart: Date?
        var voiceEnd: Date?
        let queuedAt = Date()
        /// Fala que o iPhone ainda está terminando, no modo sem Whisper.
        var appleID: Int?
        /// Motor da Apple que ouviu esta fala, mesmo que a pessoa troque de modelo.
        var recognizer: (any AppleRecognizer)?
    }

    /// O iPhone está lendo um texto em voz alta, então o microfone espera.
    @ObservationIgnored private var isSuspended = false
    @ObservationIgnored private var startFailed = false
    @ObservationIgnored private var engine: SpeechEngine?
    @ObservationIgnored private var loadedModel: SpeechModel?
    /// Conversa e escolhas da pessoa enquanto o teste automático roda.
    private struct SetAside {
        let lines: [TranscriptLine]
        let hiddenCount: Int
        let model: SpeechModel?
        let isMuted: Bool
    }

    @ObservationIgnored private var setAside: SetAside?
    /// Muda quando a conversa é apagada, para uma fala atrasada não voltar.
    @ObservationIgnored private var clearings = 0
    /// Sem Whisper: o texto do iPhone já é o final.
    private var usesApple: Bool { loadedModel?.isApple == true }
    @ObservationIgnored private let microphone = MicrophoneCapture()
    @ObservationIgnored private let classic = LiveTranscriber()
    /// Motor novo da Apple, criado só quando a pessoa o escolhe.
    @ObservationIgnored private var modern: (any AppleRecognizer)?
    private var live: any AppleRecognizer { loadedModel == .appleNew ? modern ?? classic : classic }
    /// Qual motor da Apple está em uso, para o relatório do teste.
    @ObservationIgnored private(set) var engineDetail = ""
    @ObservationIgnored private var segmenter = SpeechSegmenter()
    @ObservationIgnored private var queue: [PendingUtterance] = []
    @ObservationIgnored private var loadMonitor = LoadMonitor()
    /// Começo da voz da fala atual, até a primeira palavra aparecer.
    @ObservationIgnored private var voiceStart: Date?
    /// Fim da fala mais antiga que o modelo está transcrevendo agora.
    @ObservationIgnored private var workingSince: Date?
    /// Muda quando a escuta para, para descartar medidas interrompidas.
    @ObservationIgnored private var measuring = 0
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
        hiddenCount = lines.count
        if let data = UserDefaults.standard.data(forKey: Self.vocabularyKey),
           let saved = try? JSONDecoder().decode(Vocabulary.self, from: data) {
            vocabulary = saved
        }
        classic.words = vocabulary.words
        connect(classic)
        microphone.onInterruption = { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.phase == .listening else { return }
                self.pause()
                self.notice = "Outro app usou o microfone. A escuta volta sozinha quando ele for liberado."
                UINotificationFeedbackGenerator().notificationOccurred(.warning)
            }
        }
    }

    private func connect(_ recognizer: any AppleRecognizer) {
        recognizer.onText = { [weak self] text in
            guard let self, self.phase == .listening else { return }
            self.showPartial(self.vocabulary.corrected(text))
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
        resetSpeed()
        if model == .apple {
            classic.resetFailure()
            phase = .ready
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = false }
        if model == .appleNew { return await loadModern() }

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

    private func loadModern() async {
        do {
            try await prepareModern()
            guard loadedModel == .appleNew else { return }
            phase = .ready
        } catch {
            guard loadedModel == .appleNew else { return }
            loadedModel = nil
            phase = .failed("O motor novo da Apple não abriu. Confira a internet, que só é usada para baixar o idioma, ou escolha outro modelo nos Ajustes do app.\n\n\(error.localizedDescription)")
        }
    }

    private func prepareModern() async throws {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            let recognizer = modern as? NewAppleTranscriber ?? NewAppleTranscriber()
            recognizer.words = vocabulary.words
            connect(recognizer)
            try await recognizer.prepare { [weak self] fraction in
                guard let self, self.loadedModel == .appleNew else { return }
                self.phase = .downloading(fraction)
            }
            modern = recognizer
            engineDetail = recognizer.detail
            return
        }
        #endif
        throw CocoaError(.featureUnsupported)
    }

    // MARK: Escuta

    /// Mantém o microfone ligado enquanto o app está aberto: ao abrir, ao
    /// voltar para o app e depois de uma ligação, sem precisar de toque.
    func keepListening() async {
        while !Task.isCancelled {
            startIfPossible()
            updateLoad()
            if soundName != nil, Date() > soundNameUntil { soundName = nil }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    /// Pede o microfone logo na abertura, para já ouvir quando o modelo ficar pronto.
    func requestMicrophone() async {
        #if DEBUG
        if Self.demo != nil { return }
        #endif
        guard await !AVAudioApplication.requestRecordPermission() else {
            #if DEBUG
            // Ninguém responderia ao pedido no teste do GitHub.
            if UserDefaults.standard.bool(forKey: "autoteste") { return }
            #endif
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
        guard phase == .ready, engine != nil || usesApple, !isMuted, !isSuspended,
              UIApplication.shared.applicationState == .active,
              AVAudioApplication.shared.recordPermission == .granted
        else { return }

        do {
            segmenter = SpeechSegmenter()
            _ = microphone.drain()
            microphone.onBuffer = live.receiver
            live.start()
            guard live.isRunning || !usesApple else { return failApple() }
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
        discardMeasurements()
        if isHearingVoice { isHearingVoice = false }
        isQuiet = false
        level = 0
        smoothLevel = 0
        soundName = nil
        phase = .ready // o que já foi falado ainda termina de ser transcrito
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func clear() {
        clearings += 1
        lines = []
        hiddenCount = 0
        partial = ""
        drafts = drafts.map { _ in "" }
        if phase == .listening, live.isRunning { live.discardCurrentUtterance() }
        save()
    }

    /// Esconde as falas salvas (48h) ao reabrir o app, sem apagá-las.
    func hideHistory() {
        guard setAside == nil else { return }
        removeExpired()
        hiddenCount = lines.count
    }

    /// Mostra novamente as falas anteriores guardadas nas últimas 48 horas.
    func showHistory() {
        guard hiddenCount > 0 else { return }
        hiddenCount = 0
    }

    /// Apaga as falas com mais de 48 horas.
    func removeExpired() {
        let now = Date()
        guard lines.contains(where: { $0.isExpired(at: now) }) else { return }
        let removedHidden = lines.prefix(hiddenCount).filter { $0.isExpired(at: now) }.count
        lines.removeAll { $0.isExpired(at: now) }
        hiddenCount = min(max(0, hiddenCount - removedHidden), lines.count)
        save()
    }

    private func failApple() {
        let isNew = loadedModel == .appleNew
        pause()
        loadedModel = nil // para "Tentar de novo" funcionar
        phase = .failed(isNew
            ? "O motor novo da Apple parou de responder. Tente de novo ou escolha outro modelo nos Ajustes do app."
            : "O reconhecimento da Apple não está disponível. Libere o Reconhecimento de Fala em Ajustes > Transcreve e ative o Ditado em português em Ajustes > Geral > Teclado. Ou escolha outro modelo nos Ajustes do app.")
    }

    private func collectAudio() {
        if usesApple, !live.isRunning { return failApple() }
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
        // Em cinco passos, como as barras do símbolo, para quase não redesenhar.
        smoothLevel = max(min(loudness, 1), smoothLevel * 0.7, 0)
        let next = (smoothLevel * 5).rounded() / 5
        if level != next { level = next }
    }

    // MARK: Teste automático

    /// Guarda a conversa de lado e usa o app inteiro, menos o microfone.
    func beginTest(isSimulated: Bool) async {
        isSuspended = true
        pause()
        await workerTask?.value
        setAside = SetAside(lines: lines, hiddenCount: hiddenCount, model: loadedModel, isMuted: isMuted)
        lines = []
        hiddenCount = 0
        partial = ""
        isMuted = false
        microphone.isSimulated = isSimulated
        isSuspended = false
    }

    func endTest() async {
        isSuspended = true
        pause()
        await workerTask?.value
        microphone.isSimulated = false
        partial = ""
        if let setAside {
            lines = setAside.lines
            hiddenCount = setAside.hiddenCount
            isMuted = setAside.isMuted
            let model = setAside.model
            self.setAside = nil
            if let model { await load(model) }
        }
        isSuspended = false
    }

    func feed(_ samples: [Float]) { microphone.feed(samples) }

    /// Nada está sendo ouvido nem escrito.
    var isIdle: Bool { !segmenter.isSpeaking && !isWriting && queue.isEmpty && partial.isEmpty }

    // MARK: Velocidade

    func resetSpeed() { speed = SpeedMeter() }

    private func updateLoad() {
        #if DEBUG
        if Self.demo != nil { return }
        #endif
        let oldest = workingSince ?? queue.lazy.compactMap(\.voiceEnd).first
        loadMonitor.update(
            delay: oldest.map { Date().timeIntervalSince($0) } ?? 0,
            heat: ProcessInfo.processInfo.thermalState
        )
        if load != loadMonitor.load { load = loadMonitor.load }
    }

    /// Com a escuta parada o iOS pode congelar o app, e o tempo contado
    /// não diria nada sobre a velocidade.
    private func discardMeasurements() {
        measuring += 1
        voiceStart = nil
        workingSince = nil
        for index in queue.indices {
            queue[index].voiceStart = nil
            queue[index].voiceEnd = nil
        }
    }

    private func showPartial(_ text: String) {
        partial = text
        guard !text.isEmpty, let start = voiceStart else { return }
        speed.firstWords.add(Date().timeIntervalSince(start))
        voiceStart = nil
    }

    private func handle(_ events: [SpeechSegmenter.Event], vibrates: Bool) {
        for event in events {
            switch event {
            case .started:
                // O rascunho que já estava na tela é de uma fala anterior, baixinha.
                // Sem Whisper, ele continua: cortar aqui perderia palavras.
                if live.isRunning, !usesApple, !partial.isEmpty {
                    keepLeftoverDraft()
                    live.beginUtterance()
                }
                // A voz começou no quadro que acabou de ser analisado.
                voiceStart = Date(timeIntervalSinceNow: -SpeechSegmenter.frameDuration)
                // Avisa pelo tato quando alguém volta a falar após 5 s de silêncio.
                if vibrates, Date().timeIntervalSince(lastVoice) > 5 {
                    UIImpactFeedbackGenerator(style: .heavy).impactOccurred()
                }
            case .finished(let samples):
                // Fala cortada por ser longa não tem um fim de voz para medir.
                let silence = Double(segmenter.silenceFramesToEnd) * SpeechSegmenter.frameDuration
                queue.append(PendingUtterance(
                    samples: samples,
                    voiceStart: voiceStart,
                    voiceEnd: segmenter.mayBeSplit(samples) ? nil : Date(timeIntervalSinceNow: -silence),
                    appleID: usesApple ? live.handOverUtterance() : nil,
                    recognizer: usesApple ? live : nil
                ))
                voiceStart = nil
                drafts.append(partial)
                partial = ""
                if !usesApple { live.beginUtterance() }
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
                if !self.queue.isEmpty, !self.isSavingHeat {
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

    /// Só espera se as palavras já estão na tela pelo reconhecimento do iPhone.
    private var isSavingHeat: Bool {
        guard load.isHot, !usesApple, live.isRunning, phase == .listening, let first = queue.first else { return false }
        return HeatSaver.shouldWait(
            queued: Double(queue.reduce(0) { $0 + $1.samples.count }) / Double(SpeechSegmenter.sampleRate),
            waiting: Date().timeIntervalSince(first.queuedAt)
        )
    }

    /// O Whisper gasta quase o mesmo tempo com 2 ou com 25 segundos de áudio.
    /// Se as falas acumularam, junta várias numa vez só para alcançar a conversa.
    private func transcribeNext() async {
        if queue[0].recognizer != nil { return await finishWithApple(queue.removeFirst()) }
        let conversation = clearings
        let count = SpeechSegmenter.batchCount(of: queue.map(\.samples.count))
        var batch = Array(queue.prefix(count))
        queue.removeFirst(count)
        workingSince = batch.lazy.compactMap(\.voiceEnd).first
        // Sem palavras do iPhone nem voz clara, uma frase típica de ruído é descartada.
        var hasClearVoice = !ignoresNoise || !drafts.prefix(count).allSatisfy(\.isEmpty)
        if ignoresNoise {
            // Se o iPhone já entendeu palavras no trecho, ele nunca é descartado.
            for index in batch.indices where drafts.indices.contains(index) && drafts[index].isEmpty {
                let reading = await NoiseGate.read(batch[index].samples)
                hasClearVoice = hasClearVoice || reading.isClearVoice
                guard reading.isNoise else { continue }
                batch[index].samples = []
                show(sound: reading.soundName)
            }
        }
        await transcribeFinal(batch, hasClearVoice: hasClearVoice, conversation: conversation)
        workingSince = nil
    }

    /// Espera as últimas palavras do iPhone e guarda a fala.
    private func finishWithApple(_ utterance: PendingUtterance) async {
        let round = measuring
        let started = Date()
        let conversation = clearings
        workingSince = utterance.voiceEnd
        defer { workingSince = nil }
        var text = ""
        if let id = utterance.appleID, let recognizer = utterance.recognizer { text = await recognizer.finalText(of: id) }
        // Se o iPhone falhou no fim, vale o que a pessoa já leu na tela.
        text = vocabulary.corrected(text)
        if text.isEmpty { text = drafts.first ?? "" }
        if !drafts.isEmpty { drafts.removeFirst() }
        isWriting = !queue.isEmpty
        guard conversation == clearings else { return }
        guard text.isEmpty else {
            lines.append(TranscriptLine(text: text, isUncertain: false))
            save()
            if round == measuring { record([utterance], started: started) }
            return
        }
        guard ignoresNoise else { return }
        let reading = await NoiseGate.read(utterance.samples)
        if reading.isNoise { show(sound: reading.soundName) }
    }

    private func transcribeFinal(_ batch: [PendingUtterance], hasClearVoice: Bool, conversation: Int) async {
        let samples = batch.flatMap(\.samples)
        let round = measuring
        let started = Date()
        var output: SpeechEngine.Output?
        var hasFailed = false
        if !samples.isEmpty, let engine {
            do {
                // Com fila, não gasta tempo tentando de novo um trecho difícil.
                // Nem em respiração e ruído, que esquentariam o iPhone à toa.
                let retries = queue.isEmpty && !load.isHot && hasClearVoice
                output = try await engine.transcribe(samples, retries: retries, hint: vocabulary.hint)
                if !hasClearVoice, let text = output?.text, GhostText.isSuspicious(text) { output = nil }
            } catch {
                hasFailed = true
            }
        }
        // Troca o rascunho pelo texto final de uma vez, sem piscar.
        let draft = drafts.prefix(batch.count).filter { !$0.isEmpty }.joined(separator: " ")
        drafts.removeFirst(min(batch.count, drafts.count))
        isWriting = !queue.isEmpty
        guard conversation == clearings else { return }
        if let output, !output.text.isEmpty {
            lines.append(TranscriptLine(text: vocabulary.corrected(output.text), isUncertain: output.isUncertain))
            if round == measuring { record(batch, started: started) }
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

    private func show(sound: String?) {
        guard let sound else { return }
        soundNameUntil = Date(timeIntervalSinceNow: 4)
        if soundName != sound { soundName = sound }
    }

    private func record(_ batch: [PendingUtterance], started: Date) {
        let now = Date()
        speed.model.add(now.timeIntervalSince(started))
        for utterance in batch {
            if let start = utterance.voiceStart { speed.firstWords.add(now.timeIntervalSince(start)) }
            // Com o iPhone quente o app espera de propósito.
            if !load.isHot, let end = utterance.voiceEnd { speed.finalText.add(now.timeIntervalSince(end)) }
        }
    }

    /// Fala baixa demais para o detector, mas que o iPhone entendeu.
    private func keepLeftoverDraft() {
        guard !partial.isEmpty else { return }
        queue.append(PendingUtterance(samples: []))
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
        let reading = ignoresNoise ? await NoiseGate.read(samples) : NoiseGate.Reading()
        if reading.isNoise { return }
        guard let output = try? await engine.transcribe(samples, retries: false, hint: vocabulary.hint),
              !output.text.isEmpty, reading.isClearVoice || !GhostText.isSuspicious(output.text)
        else { return }
        let text = vocabulary.corrected(output.text)
        if utterance == current {
            showPartial(text)
        } else if utterance == current + 1, !drafts.isEmpty {
            // A fala terminou nesse meio tempo: vira o rascunho dela.
            drafts[drafts.count - 1] = text
            if let last = queue.indices.last, let start = queue[last].voiceStart {
                speed.firstWords.add(Date().timeIntervalSince(start))
                queue[last].voiceStart = nil
            }
        }
    }

    // MARK: Conversa salva só neste iPhone

    private static let vocabularyKey = "vocabulario"

    private static var fileURL: URL {
        URL.documentsDirectory.appending(path: "conversa.json")
    }

    private static func readSavedLines() -> [TranscriptLine] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        return (try? JSONDecoder().decode([TranscriptLine].self, from: data)) ?? []
    }

    private func save() {
        // O teste nunca mexe na conversa salva.
        guard setAside == nil, let data = try? JSONEncoder().encode(lines) else { return }
        try? data.write(to: Self.fileURL, options: [.atomic, .completeFileProtection])
    }

    // MARK: Telas de exemplo

    #if DEBUG
    /// Abre uma tela pronta, sem microfone nem modelo, para fotografar no
    /// simulador. Uso: argumento de abertura `-tela ouvindo`.
    static let demo = UserDefaults.standard.string(forKey: "tela")

    private func showDemo(_ name: String) {
        phase = .ready
        for (first, final, model) in [(0.4, 1.6, 0.8), (0.5, 1.8, 0.9), (0.6, 2.1, 1.1)] {
            speed.firstWords.add(first)
            speed.finalText.add(final)
            speed.model.add(model)
        }
        for word in ["Aurora", "UBS Vila Nova", "Dra. Helena"] { vocabulary.addWord(word) }
        vocabulary.addCorrection(wrong: "Elena", right: "Helena")
        if name == "quente" { load = .hot }
        if name == "muito-quente" { load = .veryHot }
        if name == "atrasado" { load = .behind }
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
            level = 0.2
        case "musica":
            phase = .listening
            level = 0.6
            soundName = "música"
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
            guard ["ouvindo", "quente", "muito-quente", "atrasado"].contains(name) || name.hasPrefix("responder") else { break }
            phase = .listening
            level = 0.9
            isHearingVoice = true
            partial = "Você quer que eu vá junto"
        }
    }
    #endif
}
