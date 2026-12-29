// Mostra se os motores novos da Apple (iOS 26 e macOS 26) aceitam português.
import Speech

@main
struct Idiomas {
    static func main() async {
        print("SpeechTranscriber disponível:", SpeechTranscriber.isAvailable)
        let precise = await SpeechTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted()
        print("SpeechTranscriber:", precise.joined(separator: " "))
        let dictation = await DictationTranscriber.supportedLocales.map { $0.identifier(.bcp47) }.sorted()
        print("DictationTranscriber:", dictation.joined(separator: " "))
    }
}
