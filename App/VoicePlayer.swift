import AVFoundation
import Observation

/// Lê um texto em voz alta com a voz do próprio iPhone, sem internet.
@MainActor
@Observable
final class VoicePlayer: NSObject, AVSpeechSynthesizerDelegate {
    private(set) var isSpeaking = false
    /// Palavra que está sendo dita agora, para marcar no texto.
    private(set) var spokenWord: NSRange?

    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var currentID: ObjectIdentifier?
    @ObservationIgnored private var onEnd: ((_ finished: Bool) -> Void)?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    /// `onEnd` recebe `true` se leu até o fim e `false` se foi parada antes.
    func speak(_ text: String, onEnd: @escaping (_ finished: Bool) -> Void) throws {
        let session = AVAudioSession.sharedInstance()
        // Com `.playback` o som sai mesmo com o iPhone no silencioso.
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)

        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = Self.bestVoice
        currentID = ObjectIdentifier(utterance)
        self.onEnd = onEnd
        spokenWord = nil
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stop() {
        guard isSpeaking else { return }
        synthesizer.stopSpeaking(at: .immediate)
        end(finished: false)
    }

    private func end(finished: Bool) {
        isSpeaking = false
        spokenWord = nil
        currentID = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let action = onEnd
        onEnd = nil
        action?(finished)
    }

    /// Prefere uma voz aprimorada, se a pessoa baixou alguma nos Ajustes.
    private static var bestVoice: AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language == "pt-BR" && $0.quality != .default }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "pt-BR")
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        end(utterance, finished: true)
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer,
        willSpeakRangeOfSpeechString characterRange: NSRange,
        utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            if self.currentID == id { self.spokenWord = characterRange }
        }
    }

    /// O sistema também pode cortar a leitura, por exemplo numa ligação.
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        end(utterance, finished: false)
    }

    private nonisolated func end(_ utterance: AVSpeechUtterance, finished: Bool) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in
            // Ignora avisos atrasados de uma leitura que já foi parada.
            if self.currentID == id { self.end(finished: finished) }
        }
    }

    #if DEBUG
    /// Mostra a leitura parada numa palavra, para fotografar.
    func showDemo(word: NSRange) {
        isSpeaking = true
        spokenWord = word
    }
    #endif
}
