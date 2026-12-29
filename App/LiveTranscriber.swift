import AVFoundation
import Speech

/// Mostra as palavras quase na hora em que são ditas, com o reconhecimento de
/// fala do próprio iPhone. Com o Whisper é só um rascunho, que ele corrige.
/// Sem o Whisper, é também o texto final.
/// Funciona apenas no aparelho; se não der, o áudio nunca vai para a Apple.
@MainActor
final class LiveTranscriber: AppleRecognizer {
    /// Texto da fala atual, cada vez que muda.
    var onText: (@MainActor (String) -> Void)?
    /// Nomes e siglas que a pessoa cadastrou.
    var words: [String] = []
    /// Se for falso com o microfone ligado, a prévia é feita pelo Whisper.
    private(set) var isRunning = false

    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "pt-BR"))
    private let input = AudioInput()
    private var task: SFSpeechRecognitionTask?
    private var session = 0
    private var startedAt = Date()
    private var quickFailures = 0
    /// O que já foi reconhecido nesta fala antes de a sessão reiniciar.
    private var previousText = ""
    private var sessionText = ""
    private var hasFailed = false
    /// Falas encerradas que ainda esperam as últimas palavras.
    private var closing: [Int: Closing] = [:]

    private struct Closing {
        let previousText: String
        var text: String
        var hasEnded = false
        let task: SFSpeechRecognitionTask?
    }

    private var isAvailable: Bool {
        !hasFailed
            && SFSpeechRecognizer.authorizationStatus() == .authorized
            && recognizer?.supportsOnDeviceRecognition == true
    }

    nonisolated static func requestPermission() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            SFSpeechRecognizer.requestAuthorization { _ in continuation.resume() }
        }
    }

    /// Recebe o áudio direto do microfone, na thread de áudio.
    var receiver: @Sendable (AVAudioPCMBuffer) -> Void {
        let input = input
        return { input.append($0) }
    }

    func start() {
        guard isAvailable else { return }
        isRunning = true
        quickFailures = 0
        beginUtterance()
    }

    func stop() {
        isRunning = false
        closeSession()
    }

    /// A fala terminou: a próxima começa com o texto vazio.
    func beginUtterance() {
        guard isRunning else { return }
        previousText = ""
        openSession()
    }

    /// Permite tentar de novo depois de a pessoa mudar algo nos Ajustes.
    func resetFailure() { hasFailed = false }

    /// Encerra a fala sem jogar fora o que o iPhone ainda está escrevendo, e
    /// já abre a próxima. O texto completo sai em `finalText(of:)`.
    func handOverUtterance() -> Int? {
        guard isRunning else { return nil }
        let id = session
        closing[id] = Closing(previousText: previousText, text: sessionText, task: task)
        task = nil // continua até o fim, em vez de ser cancelada
        beginUtterance()
        return id
    }

    func discardCurrentUtterance() {
        beginUtterance()
    }

    func finalText(of id: Int) async -> String {
        let limit = Date(timeIntervalSinceNow: 2)
        while closing[id]?.hasEnded == false, Date() < limit {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard let done = closing.removeValue(forKey: id) else { return "" }
        if !done.hasEnded { done.task?.cancel() }
        return joined(done.previousText, done.text)
    }

    private func closeSession() {
        session += 1 // resultados atrasados da sessão antiga são ignorados
        input.replace(with: nil)
        task?.cancel()
        task = nil
    }

    private func openSession() {
        closeSession()
        guard let recognizer else { return }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        request.contextualStrings = words
        sessionText = ""
        startedAt = Date()
        input.replace(with: request)

        let id = session
        task = recognizer.recognitionTask(with: request) { @Sendable [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let hasEnded = error != nil || result?.isFinal == true
            Task { @MainActor in self?.receive(text, hasEnded: hasEnded, from: id) }
        }
    }

    private func receive(_ text: String?, hasEnded: Bool, from id: Int) {
        if closing[id] != nil {
            if let text, !text.isEmpty { closing[id]?.text = text }
            if hasEnded { closing[id]?.hasEnded = true }
            return
        }
        guard isRunning, id == session else { return }
        if let text, !text.isEmpty {
            sessionText = text
            onText?(joined(previousText, text))
        }
        guard hasEnded else { return }

        // O iPhone encerra sozinho depois de um tempo em silêncio: abre outra.
        previousText = joined(previousText, sessionText)
        let wasQuick = Date().timeIntervalSince(startedAt) < 1 && sessionText.isEmpty
        quickFailures = wasQuick ? quickFailures + 1 : 0
        if quickFailures >= 5 {
            hasFailed = true
            stop()
        } else {
            openSession()
        }
    }

    private func joined(_ first: String, _ second: String) -> String {
        [first, second].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Entrega o áudio à sessão aberta no momento, com trava entre as threads.
private final class AudioInput: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?

    func replace(with new: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock()
        let old = request
        request = new
        lock.unlock()
        old?.endAudio()
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        request?.append(buffer)
    }
}
