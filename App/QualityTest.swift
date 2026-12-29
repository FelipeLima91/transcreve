import AVFoundation
import Observation
import UIKit

/// Teste automático: fala frases conhecidas, compara com o texto que saiu e
/// anota temperatura, processamento, memória e bateria num relatório.
@MainActor
@Observable
final class QualityTest {
    enum Source { case synthetic, microphone }

    struct Options {
        var models: [SpeechModel]
        var source = Source.synthetic
        /// Repete as frases até dar este tempo. Zero faz uma rodada só.
        var minutes = 0.0
    }

    private struct PhraseResult { let expected: String, got: String }

    private struct Sample {
        let time: TimeInterval
        let heat: ProcessInfo.ThermalState
        let cpu: Double
        let memory: Double
        let battery: Float
    }

    private(set) var isRunning = false
    private(set) var status = ""
    private(set) var latest = ""
    private(set) var report: URL?
    private(set) var summary: [String] = []

    @ObservationIgnored private var stopRequested = false
    @ObservationIgnored private var wasInterrupted = false
    @ObservationIgnored private var audio: [Float] = []
    @ObservationIgnored private var samples: [Sample] = []

    static let phrases: [String] = {
        guard let url = Bundle.main.url(forResource: "FrasesTeste", withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init)
    }()

    func stop() {
        stopRequested = true
        status = "Terminando"
    }

    func run(_ options: Options, store: TranscriptionStore) async {
        guard !isRunning else { return }
        isRunning = true
        stopRequested = false
        wasInterrupted = false
        report = nil
        summary = []
        latest = ""
        UIDevice.current.isBatteryMonitoringEnabled = true
        status = "Preparando"

        var voices: [(text: String, sound: [Float])] = []
        if options.source == .synthetic {
            for phrase in Self.phrases { voices.append((phrase, await SyntheticVoice.samples(for: phrase))) }
        }
        var sections = [header(options)]
        if options.source == .synthetic, voices.contains(where: \.sound.isEmpty) {
            sections.append("O iPhone não conseguiu gerar a voz em português. Baixe uma em Ajustes > Acessibilidade > Conteúdo Falado > Vozes.")
            summary = ["Falta uma voz em português"]
        } else {
            await store.beginTest(isSimulated: options.source == .synthetic)
            for (index, model) in options.models.enumerated() where !stopRequested {
                // Para medir calor, os dois começam frios.
                if index > 0 || options.minutes > 0 { await coolDown() }
                if stopRequested { break }
                sections.append(await test(model, options: options, voices: voices, store: store))
            }
            status = "Terminando"
            await store.endTest()
        }
        if wasInterrupted { sections.append("O teste parou porque o app saiu da tela.") }
        save(sections.joined(separator: "\n\n"))
        UIDevice.current.isBatteryMonitoringEnabled = false
        status = ""
        isRunning = false
    }

    // MARK: Um modelo

    private func test(
        _ model: SpeechModel, options: Options, voices: [(text: String, sound: [Float])], store: TranscriptionStore
    ) async -> String {
        let title = "== \(model.name) =="
        status = "Preparando: \(model.name)"
        await store.load(model)
        guard await waitUntilListening(store) else {
            summary.append("\(model.name): não abriu")
            if case .failed(let message) = store.phase { return "\(title)\n\(message)" }
            return "\(title)\nO modelo não começou a ouvir."
        }
        store.resetSpeed()
        let firstLine = store.lines.count
        samples = []
        audio = []
        let began = Date()
        let sampling = Task { await self.sampleDevice(since: began) }
        let feeding = options.source == .synthetic ? Task { await self.feed(store) } : nil

        var results: [PhraseResult] = []
        var invented: [String] = []
        if options.source == .synthetic {
            repeat {
                for voice in voices where shouldContinue(store) {
                    status = "\(model.name): frase \(results.count + 1)"
                    let got = await play(voice.sound, store: store)
                    results.append(PhraseResult(expected: voice.text, got: got))
                    latest = got.isEmpty ? "(nada)" : got
                }
                if shouldContinue(store) {
                    // Só um sopro: qualquer texto aqui foi inventado.
                    let got = await play(SyntheticVoice.breath, store: store)
                    if !got.isEmpty { invented.append(got) }
                }
            } while shouldContinue(store) && Date().timeIntervalSince(began) < options.minutes * 60
        } else {
            status = "Ouvindo. Rode o script no Mac"
            while shouldContinue(store) {
                if let line = store.lines.last?.text { latest = line }
                try? await Task.sleep(for: .milliseconds(300))
            }
            let got = store.lines.dropFirst(firstLine).map(\.text).joined(separator: " ")
            let once = Self.phrases.joined(separator: " ")
            // O script pode ter repetido as frases.
            let rounds = Double(QualityScore.words(got).count) / Double(max(QualityScore.words(once).count, 1))
            let expected = Array(repeating: once, count: max(1, Int(rounds.rounded()))).joined(separator: " ")
            results = [PhraseResult(expected: expected, got: got)]
        }
        sampling.cancel()
        feeding?.cancel()
        samples.append(DeviceMeter.sample(since: began, previous: nil).sample(cpu: samples.last?.cpu ?? 0))
        return ([title] + describe(model, results: results, invented: invented, speed: store.speed, source: options.source, engineDetail: store.engineDetail))
            .joined(separator: "\n")
    }

    private func shouldContinue(_ store: TranscriptionStore) -> Bool {
        if UIApplication.shared.applicationState == .background {
            wasInterrupted = true
            stopRequested = true
        }
        if case .failed = store.phase { return false }
        return !stopRequested
    }

    private func waitUntilListening(_ store: TranscriptionStore) async -> Bool {
        // Inclui o tempo de baixar e preparar o modelo.
        let limit = Date(timeIntervalSinceNow: 30 * 60)
        while store.phase != .listening {
            guard shouldContinue(store), Date() < limit else { return false }
            try? await Task.sleep(for: .milliseconds(200))
        }
        return true
    }

    /// Toca um som e devolve o que foi escrito por causa dele.
    private func play(_ sound: [Float], store: TranscriptionStore) async -> String {
        let first = store.lines.count
        audio += sound + [Float](repeating: 0, count: SpeechSegmenter.sampleRate * 3 / 2)
        while !audio.isEmpty, shouldContinue(store) { try? await Task.sleep(for: .milliseconds(100)) }
        let limit = Date(timeIntervalSinceNow: 20)
        while !store.isIdle, Date() < limit, shouldContinue(store) { try? await Task.sleep(for: .milliseconds(100)) }
        return store.lines.dropFirst(first).map(\.text).joined(separator: " ")
    }

    /// Entrega o som no ritmo real, como o microfone faria.
    private func feed(_ store: TranscriptionStore) async {
        let clock = ContinuousClock()
        var next = clock.now
        while !Task.isCancelled {
            if store.phase == .listening {
                var frame = Array(audio.prefix(SpeechSegmenter.frameSize))
                audio.removeFirst(frame.count)
                frame += [Float](repeating: 0, count: SpeechSegmenter.frameSize - frame.count)
                // Um ambiente nunca é totalmente mudo.
                store.feed(frame.map { $0 + Float.random(in: -0.0005...0.0005) })
            }
            next = max(next + .milliseconds(100), clock.now - .milliseconds(200))
            try? await clock.sleep(until: next)
        }
    }

    /// Sem isto, o segundo modelo começaria com o calor do primeiro.
    private func coolDown() async {
        let limit = Date(timeIntervalSinceNow: 15 * 60)
        while ProcessInfo.processInfo.thermalState != .nominal, Date() < limit, !stopRequested {
            status = "Esperando o iPhone esfriar"
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private func sampleDevice(since began: Date) async {
        var previous = DeviceMeter.sample(since: began, previous: nil)
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(5))
            guard !Task.isCancelled else { return }
            let current = DeviceMeter.sample(since: began, previous: previous)
            samples.append(current.sample(cpu: current.cpu))
            previous = current
        }
    }

    // MARK: Relatório

    private func header(_ options: Options) -> String {
        """
        Teste do Transcreve
        \(Date().formatted(date: .numeric, time: .shortened))
        iOS \(UIDevice.current.systemVersion), \(DeviceMeter.modelName)
        Som: \(options.source == .synthetic ? "voz do iPhone, direto no app, sem microfone" : "microfone")
        Pouca Energia: \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "ligado" : "desligado")
        Carregando: \([.charging, .full].contains(UIDevice.current.batteryState) ? "sim, e isso também esquenta" : "não")
        """
    }

    private func describe(
        _ model: SpeechModel, results: [PhraseResult], invented: [String], speed: SpeedMeter, source: Source,
        engineDetail: String
    ) -> [String] {
        let total = results.reduce(0) { $0 + QualityScore.words($1.expected).count }
        let wrong = results.reduce(0) { $0 + QualityScore.errors(expected: $1.expected, got: $1.got) }
        let accuracy = total == 0 ? 0 : max(0, 100 - 100 * Double(wrong) / Double(total))
        let hottest = samples.max { $0.heat.rawValue < $1.heat.rawValue }
        let averageCPU = samples.isEmpty ? 0 : samples.map(\.cpu).reduce(0, +) / Double(samples.count)
        summary.append("\(model.name): \(Int(accuracy.rounded()))% certo, \(hottest?.heat.label ?? "sem medida")")

        var lines = [
            "Palavras certas: \(accuracy.oneDecimal)% (\(wrong) erros em \(total) palavras)",
            "Primeiras palavras: \(speed.firstWords.typical.map { $0.oneDecimal + " s" } ?? "sem medida")",
            "Texto final: \(speed.finalText.typical.map { $0.oneDecimal + " s" } ?? "sem medida")",
            "Temperatura: começou \(samples.first?.heat.label ?? "?"), máxima \(hottest?.heat.label ?? "?")"
                + (hottest.map { $0.heat == .nominal ? "" : " aos \($0.time.clock)" } ?? ""),
            "Tempo em cada nível: \(heatTimes)",
            "Processador, só do app: média \(Int(averageCPU))%, máximo \(Int(samples.map(\.cpu).max() ?? 0))% (100% é um núcleo)",
            "A parte pesada dos modelos quase não aparece no processador. Compare pela temperatura e pela bateria.",
            "Memória máxima do app: \(Int(samples.map(\.memory).max() ?? 0)) MB",
        ]
        if let first = samples.first?.battery, let last = samples.last?.battery, first >= 0 {
            lines.append("Bateria: de \(Int(first * 100))% para \(Int(last * 100))%")
        }
        if model == .appleNew { lines.append("Motor: \(engineDetail)") }
        if source == .synthetic {
            lines.append("Texto inventado com sopro: " + (invented.isEmpty ? "nenhum" : invented.joined(separator: " | ")))
        }
        lines.append("\nFrases")
        for result in results {
            let count = QualityScore.errors(expected: result.expected, got: result.got)
            lines.append(count == 0 ? "[ok] \(result.expected)" : "[\(count) erro\(count == 1 ? "" : "s")] \(result.expected)")
            if count > 0 { lines.append("     saiu: \(result.got.isEmpty ? "(nada)" : result.got)") }
        }
        lines.append("\nTempo   temperatura   processador   memória   bateria")
        for sample in samples {
            lines.append("\(sample.time.clock)   \(sample.heat.label)   \(Int(sample.cpu))%   \(Int(sample.memory)) MB   "
                + (sample.battery < 0 ? "?" : "\(Int(sample.battery * 100))%"))
        }
        return lines
    }

    /// O iOS não informa graus aos apps, então o que se mede é o tempo.
    private var heatTimes: String {
        var seconds: [Int: Double] = [:]
        var last = 0.0
        for sample in samples {
            seconds[sample.heat.rawValue, default: 0] += sample.time - last
            last = sample.time
        }
        let parts = seconds.sorted { $0.key < $1.key }.compactMap { level, time in
            ProcessInfo.ThermalState(rawValue: level).map { "\($0.label) \(time.clock)" }
        }
        return parts.isEmpty ? "sem medida" : parts.joined(separator: ", ")
    }

    private func save(_ text: String) {
        let url = URL.temporaryDirectory.appending(path: "Teste do Transcreve.txt")
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
            report = url
        } catch {
            summary.append("Não foi possível salvar o relatório")
        }
    }

    // MARK: Aparelho

    private struct DeviceMeter {
        let time: TimeInterval
        let clock: Double
        let cpuTime: Double
        var cpu = 0.0

        static func sample(since began: Date, previous: DeviceMeter?) -> DeviceMeter {
            var usage = rusage()
            getrusage(RUSAGE_SELF, &usage)
            let used = Double(usage.ru_utime.tv_sec + usage.ru_stime.tv_sec)
                + Double(usage.ru_utime.tv_usec + usage.ru_stime.tv_usec) / 1_000_000
            let now = Date().timeIntervalSinceReferenceDate
            var meter = DeviceMeter(time: Date().timeIntervalSince(began), clock: now, cpuTime: used)
            if let previous, now > previous.clock { meter.cpu = 100 * (used - previous.cpuTime) / (now - previous.clock) }
            return meter
        }

        @MainActor
        func sample(cpu: Double) -> Sample {
            Sample(
                time: time, heat: ProcessInfo.processInfo.thermalState, cpu: cpu,
                memory: Self.memory, battery: UIDevice.current.batteryLevel
            )
        }

        private static var memory: Double {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            let result = withUnsafeMutablePointer(to: &info) { pointer in
                pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                    task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
                }
            }
            return result == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
        }

        /// Por exemplo "iPhone18,3".
        static var modelName: String {
            var info = utsname()
            uname(&info)
            return withUnsafeBytes(of: &info.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        }
    }
}

/// Voz do próprio iPhone, gerada como som, sem tocar no alto-falante.
@MainActor
enum SyntheticVoice {
    private final class Collector: @unchecked Sendable {
        private let lock = NSLock()
        private var chunks: [Float] = []
        private var hasEnded = false

        func add(_ samples: [Float]) { lock.withLock { chunks += samples } }
        func end() { lock.withLock { hasEnded = true } }
        var result: [Float]? { lock.withLock { hasEnded ? chunks : nil } }
    }

    static func samples(for text: String) async -> [Float] {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = VoicePlayer.bestVoice
        guard utterance.voice != nil else { return [] }
        let collector = Collector()
        synthesizer.write(utterance) { @Sendable buffer in
            guard let buffer = buffer as? AVAudioPCMBuffer, buffer.frameLength > 0 else { return collector.end() }
            collector.add(convert(buffer))
        }
        let limit = Date(timeIntervalSinceNow: 30)
        while Date() < limit {
            if let result = collector.result { return result }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return []
    }

    private nonisolated static func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: Double(SpeechSegmenter.sampleRate), channels: 1, interleaved: false
        ), let converter = AVAudioConverter(from: buffer.format, to: format) else { return [] }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 256
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return [] }
        var wasDelivered = false
        converter.convert(to: output, error: nil) { _, status in
            status.pointee = wasDelivered ? .endOfStream : .haveData
            defer { wasDelivered = true }
            return wasDelivered ? nil : buffer
        }
        guard let channel = output.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }

    /// Ruído suave que sobe e desce por 4 segundos, parecido com respiração.
    static var breath: [Float] {
        var smooth: Float = 0
        return (0..<SpeechSegmenter.sampleRate * 4).map { index in
            smooth += (Float.random(in: -1...1) - smooth) * 0.4
            return smooth * 0.05 * abs(sin(Float(index) / Float(SpeechSegmenter.sampleRate) * .pi / 1.5))
        }
    }
}

extension ProcessInfo.ThermalState {
    /// O iOS não informa graus aos apps, só estes quatro níveis.
    var label: String {
        switch self {
        case .nominal: "normal"
        case .fair: "morno"
        case .serious: "quente"
        case .critical: "muito quente"
        @unknown default: "desconhecida"
        }
    }
}

private extension Double {
    var oneDecimal: String {
        formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR")))
    }

    var clock: String { String(format: "%02d:%02d", Int(self) / 60, Int(self) % 60) }
}
