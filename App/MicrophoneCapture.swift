import AVFoundation

/// Captura o microfone e entrega áudio em 16 kHz mono, o formato do Whisper.
final class MicrophoneCapture: @unchecked Sendable {
    enum CaptureError: LocalizedError {
        case unavailable

        var errorDescription: String? {
            "O microfone não está disponível. Feche outros apps que o usam e tente de novo."
        }
    }

    private let lock = NSLock()
    private var pending: [Float] = []
    private var engine = AVAudioEngine()
    private var observers: [NSObjectProtocol] = []

    /// Chamado na thread principal quando o sistema interrompe a captura
    /// (ligação, Siri, troca de microfone que falhou).
    var onInterruption: (() -> Void)?

    /// Recebe o áudio original do microfone, na thread de áudio.
    /// Definido antes de `start()` e nunca trocado com o microfone ligado.
    var onBuffer: (@Sendable (AVAudioPCMBuffer) -> Void)?

    /// No teste automático o som vem de `feed`, sem ligar o microfone.
    var isSimulated = false

    func start() throws {
        guard !isSimulated else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        // Sem isto o iPhone bloqueia a vibração enquanto grava.
        try? session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
        observe(session)
        do {
            try startEngine()
        } catch {
            stop()
            throw error
        }
    }

    func stop() {
        guard !isSimulated else { return }
        observers.forEach { NotificationCenter.default.removeObserver($0) }
        observers = []
        stopEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    /// Entrega som em 16 kHz como se viesse do microfone.
    func feed(_ samples: [Float]) {
        guard isSimulated,
              let format = AVAudioFormat(
                  commonFormat: .pcmFormatFloat32, sampleRate: Double(SpeechSegmenter.sampleRate),
                  channels: 1, interleaved: false
              ),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
              let channel = buffer.floatChannelData?[0]
        else { return }
        for (index, sample) in samples.enumerated() { channel[index] = sample }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        onBuffer?(buffer)
        lock.lock()
        pending.append(contentsOf: samples)
        lock.unlock()
    }

    /// Retira o áudio acumulado desde a última chamada.
    func drain() -> [Float] {
        lock.lock()
        defer { lock.unlock() }
        let samples = pending
        pending = []
        return samples
    }

    private func startEngine() throws {
        engine = AVAudioEngine()
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let outputFormat = AVAudioFormat(
                  commonFormat: .pcmFormatFloat32,
                  sampleRate: Double(SpeechSegmenter.sampleRate),
                  channels: 1,
                  interleaved: false
              ),
              let converter = AVAudioConverter(from: inputFormat, to: outputFormat)
        else { throw CaptureError.unavailable }

        // Pedaços pequenos, para as palavras aparecerem logo.
        input.installTap(onBus: 0, bufferSize: 2_048, format: inputFormat) { [weak self, onBuffer] buffer, _ in
            onBuffer?(buffer)
            self?.append(buffer, using: converter, format: outputFormat)
        }
        engine.prepare()
        try engine.start()
    }

    private func stopEngine() {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
    }

    private func append(_ buffer: AVAudioPCMBuffer, using converter: AVAudioConverter, format: AVAudioFormat) {
        let ratio = format.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 64
        guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }

        var delivered = false
        var error: NSError?
        converter.convert(to: output, error: &error) { _, status in
            if delivered {
                status.pointee = .noDataNow
                return nil
            }
            delivered = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return }

        let samples = UnsafeBufferPointer(start: channel, count: Int(output.frameLength))
        lock.lock()
        pending.append(contentsOf: samples)
        lock.unlock()
    }

    private func observe(_ session: AVAudioSession) {
        let center = NotificationCenter.default

        observers.append(center.addObserver(
            forName: AVAudioSession.interruptionNotification, object: session, queue: .main
        ) { [weak self] notification in
            guard let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
                  AVAudioSession.InterruptionType(rawValue: raw) == .began
            else { return }
            self?.onInterruption?()
        })

        // Microfone conectado ou desconectado: religa com o novo formato.
        observers.append(center.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main
        ) { [weak self] notification in
            guard let self, notification.object as? AVAudioEngine === self.engine else { return }
            self.stopEngine()
            do {
                try self.startEngine()
            } catch {
                self.onInterruption?()
            }
        })
    }
}
