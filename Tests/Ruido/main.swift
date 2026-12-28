import AVFoundation

// Uso: noise-tests <pasta com falas> <pasta com sons que não são voz>

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: input)
    let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    let converter = AVAudioConverter(from: file.processingFormat, to: format)!
    let ratio = 16_000 / file.processingFormat.sampleRate
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * ratio) + 1_024)!
    var delivered = false
    converter.convert(to: output, error: nil) { _, status in
        status.pointee = delivered ? .endOfStream : .haveData
        defer { delivered = true }
        return delivered ? nil : input
    }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

func files(_ path: String) throws -> [URL] {
    try FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)
        .filter { ["wav", "aiff"].contains($0.pathExtension) }
        .sorted { $0.path < $1.path }
}

func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok     \(name)" : "FALHOU \(name)")
    if !condition { exit(1) }
}

func strength(_ samples: [Float]) -> Float {
    (samples.reduce(0) { $0 + $1 * $1 } / Float(max(samples.count, 1))).squareRoot()
}

/// Repete o som até ter 3 segundos.
func repeated(_ samples: [Float], count: Int = 48_000) -> [Float] {
    samples.isEmpty ? [] : (0..<count).map { samples[$0 % samples.count] }
}

let voices = try files(CommandLine.arguments[1]).map(load)
let sounds = try files(CommandLine.arguments[2])
check(!voices.isEmpty && !sounds.isEmpty, "há falas e sons para testar")
check(voices.allSatisfy { strength($0) > 0.001 }, "as falas têm som")

for (index, voice) in voices.enumerated() {
    let isNoise = await NoiseGate.isNoise(voice)
    check(!isNoise, "fala \(index + 1) limpa é mantida")
}

var discarded = 0
var lost = 0
var mixes = 0
for url in sounds {
    let sound = repeated(try load(url))
    guard strength(sound) > 0 else { continue }
    let isNoise = await NoiseGate.isNoise(sound)
    if isNoise { discarded += 1 }
    print("       \(url.lastPathComponent): \(isNoise ? "descartado" : "mantido")")
    // Voz e barulho com a mesma força.
    for voice in voices {
        let gain = strength(voice) / strength(sound)
        let mix = zip(voice, repeated(sound, count: voice.count)).map { $0 + $1 * gain }
        mixes += 1
        if await NoiseGate.isNoise(mix) { lost += 1 }
    }
}
print("       \(discarded) de \(sounds.count) sons descartados; \(lost) de \(mixes) falas com barulho perdidas")
check(discarded > 0, "algum barulho é descartado")
check(lost == 0, "fala com barulho da mesma força é mantida")
