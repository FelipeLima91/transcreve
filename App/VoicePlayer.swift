import AVFoundation
import Observation

/// Lê um texto em voz alta com a voz do próprio iPhone, sem internet.
@MainActor
@Observable
final class VoicePlayer: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var currentID: ObjectIdentifier?
    @ObservationIgnored private var onEnd: (() -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `onEnd` é chamado quando a leitura termina ou é parada.
    func speak(_ text: String, onEnd: @escaping () -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        // Com `.playback` o som sai mesmo com o iPhone no silencioso.
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        currentID = ObjectIdentifier(utterance)
        self.onEnd = onEnd
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard isSpeaking else { return }
        synthesizer.stopSpeaking(at: .immediate)
        end()
    }

    private func end() {
        isSpeaking = false
        currentID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let action = onEnd
        onEnd = nil
        action?()
    }

    /// Prefere uma voz aprimorada, se a pessoa baixou alguma nos Ajustes.
    private static var bestVoice: AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "pt-BR" && $0.quality != .default }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    /// O sistema também pode cortar a leitura, por exemplo numa ligação.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finish(utterance)
    }

    private nonisolated func finish(_ utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            // Ignora avisos atrasados de uma leitura que já foi parada.
            if self.currentID == id { self.end() }
        }
    }
}
