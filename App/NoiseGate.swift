import AVFoundation
import SoundAnalysis

/// Diz se um trecho é só barulho, com o classificador de sons do próprio
/// iPhone. Na dúvida responde que não: é melhor mostrar um texto errado do
/// que esconder algo que alguém disse.
enum NoiseGate {
    private static let window = 1.0
    /// Qualquer sinal de voz acima disto mantém o trecho.
    private static let voiceLimit = 0.1
    /// O classificador precisa reconhecer outro som com esta certeza.
    private static let noiseLimit = 0.5

    private static let voices: Set<String> = [
        "speech", "shout", "yell", "battle_cry", "children_shouting", "screaming", "whispering",
        "babble", "chatter", "crowd", "laughter", "baby_laughter", "giggling", "snicker",
        "belly_laugh", "chuckle_chortle", "crying_sobbing", "baby_crying", "sigh",
        "singing", "choir_singing", "yodeling", "rapping", "humming",
    ]

    static func isNoise(_ samples: [Float]) async -> Bool {
        // Respostas curtas, como "sim" e "não", nunca são descartadas.
        guard Double(samples.count) >= window * Double(SpeechSegmenter.sampleRate) else { return false }
        return await Task.detached(priority: .userInitiated) { classify(samples) }.value
    }

    private static func classify(_ samples: [Float]) -> Bool {
        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: Double(SpeechSegmenter.sampleRate),
            channels: 1, interleaved: false
        ),
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
            let channel = buffer.floatChannelData?[0],
            let request = try? SNClassifySoundRequest(classifierIdentifier: .version1)
        else { return false }
        samples.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: samples.count) }
        buffer.frameLength = AVAudioFrameCount(samples.count)
        request.windowDuration = CMTime(seconds: window, preferredTimescale: 16_000)

        let listener = Listener()
        let analyzer = SNAudioStreamAnalyzer(format: format)
        guard (try? analyzer.add(request, withObserver: listener)) != nil else { return false }
        analyzer.analyze(buffer, atAudioFramePosition: 0)
        analyzer.completeAnalysis()

        let windows = listener.windows
        guard !listener.hasFailed, !windows.isEmpty else { return false }
        return windows.allSatisfy { $0.voice < voiceLimit }
            && windows.filter { $0.other >= noiseLimit }.count * 2 >= windows.count
    }

    private final class Listener: NSObject, SNResultsObserving {
        private(set) var windows: [(voice: Double, other: Double)] = []
        private(set) var hasFailed = false

        func request(_ request: SNRequest, didProduce result: SNResult) {
            guard let result = result as? SNClassificationResult else { return }
            var voice = 0.0, other = 0.0
            for item in result.classifications {
                if voices.contains(item.identifier) {
                    voice = max(voice, item.confidence)
                } else if item.identifier != "silence" { // voz baixa pode parecer silêncio
                    other = max(other, item.confidence)
                }
            }
            windows.append((voice, other))
        }

        func request(_ request: SNRequest, didFailWithError error: Error) { hasFailed = true }
    }
}
