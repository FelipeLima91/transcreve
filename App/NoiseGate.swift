import AVFoundation
import SoundAnalysis

/// Diz se um trecho é voz ou barulho, com o classificador de sons do próprio
/// iPhone. Na dúvida é voz: é melhor mostrar um texto errado do que esconder
/// algo que alguém disse.
enum NoiseGate {
    struct Reading {
        /// Maior certeza de voz no trecho, de 0 a 1.
        var voice = 1.0
        var isNoise = false
        /// Nome do som em português, se for um dos conhecidos.
        var soundName: String?
        /// Quase certeza de que ninguém falou. Voz de verdade passa muito disso.
        var hasNoVoice: Bool { voice < voiceLimit }
        /// Voz bem reconhecida: nem uma frase suspeita é descartada.
        var isClearVoice: Bool { voice >= 0.5 }
    }

    private static let names = [
        "breathing": "respiração", "gasp": "respiração", "sigh": "respiração", "snoring": "ronco",
        "cough": "tosse", "sneeze": "espirro", "music": "música", "clapping": "palmas", "applause": "aplausos",
        "knock": "batidas", "door": "porta", "door_slam": "porta batendo", "door_bell": "campainha",
        "tap": "batidas", "thump_thud": "batidas", "drum": "batidas", "drum_kit": "batidas", "typing": "teclado",
        "dog_bark": "cachorro", "dog": "cachorro", "cat": "gato", "bird": "pássaros", "telephone_bell_ringing": "telefone",
        "ringtone": "telefone", "alarm_clock": "despertador", "siren": "sirene", "car_horn": "buzina",
        "engine": "motor", "traffic_noise": "trânsito", "vacuum_cleaner": "aspirador", "wind": "vento",
        "rain": "chuva", "water": "água", "water_tap_faucet": "torneira", "dishes_pots_pans": "louça",
    ]
    private static let window = 1.0
    /// Qualquer sinal de voz acima disto mantém o trecho.
    private static let voiceLimit = 0.1
    /// O classificador precisa reconhecer outro som com esta certeza.
    private static let noiseLimit = 0.5

    private static let voices: Set<String> = [
        "speech", "shout", "yell", "battle_cry", "children_shouting", "screaming", "whispering",
        "babble", "chatter", "crowd", "laughter", "baby_laughter", "giggling", "snicker",
        "belly_laugh", "chuckle_chortle", "crying_sobbing", "baby_crying",
        "singing", "choir_singing", "yodeling", "rapping", "humming",
    ]

    static func read(_ samples: [Float]) async -> Reading {
        guard Double(samples.count) >= window * Double(SpeechSegmenter.sampleRate) else { return Reading() }
        return await Task.detached(priority: .userInitiated) { classify(samples) }.value
    }

    private static func classify(_ samples: [Float]) -> Reading {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: Double(SpeechSegmenter.sampleRate),
            channels: 1, interleaved: false
        ),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0],
            let request = try? SNClassifySoundRequest(classifierIdentifier: .version1)
        else { return Reading() }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        request.windowDuration = CMTime(seconds: window, preferredTimescale: 16_000)

        let listener = Listener()
        let analyzer = SNAudioStreamAnalyzer(format: format)
        guard (try? analyzer.add(request, withObserver: listener)) != nil else { return Reading() }
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()

        let windows = listener.windows
        guard !listener.hasFailed, !windows.isEmpty else { return Reading() }
        let isNoise = windows.allSatisfy { $0.voice < voiceLimit }
            && windows.filter { $0.other >= noiseLimit }.count * 2 >= windows.count
        let loudest = windows.max { $0.other < $1.other }
        return Reading(
            voice: windows.map(\.voice).max() ?? 1,
            isNoise: isNoise,
            soundName: loudest.flatMap { $0.other >= noiseLimit ? names[$0.sound] : nil }
        )
    }

    private final class Listener: NSObject, SNResultsObserving {
        private(set) var windows: [(voice: Double, other: Double, sound: String)] = []
        private(set) var hasFailed = false

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            var voice = 0.0, other = 0.0, sound = ""
            for item in result.classifications {
                if voices.contains(item.identifier) {
                    voice = max(voice, item.confidence)
                } else if item.identifier != "silence", item.confidence > other { // voz baixa pode parecer silêncio
                    other = item.confidence
                    sound = item.identifier
                }
            }
            windows.append((voice, other, sound))
        }

        func request(_ request: SNRequest, didFailWithError error: Error) { hasFailed = true }
    }
}
