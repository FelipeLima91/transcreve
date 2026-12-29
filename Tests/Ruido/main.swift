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
    let reading = await NoiseGate.read(voice)
    print("       fala \(index + 1): voz \(reading.voice)")
    check(!reading.isNoise && reading.isClearVoice && !reading.hasNoVoice, "fala \(index + 1) limpa é voz clara")
}

var discarded = 0
var lost = 0
var mixes = 0
for url in sounds {
    let sound = repeated(try load(url))
    guard strength(sound) > 0 else { continue }
    let reading = await NoiseGate.read(sound)
    let isNoise = reading.isNoise
    if isNoise { discarded += 1 }
    print("       \(url.lastPathComponent): \(isNoise ? "descartado" : "mantido"), voz \(reading.voice), som \(reading.soundName ?? "-")")
    // Voz e barulho com a mesma força.
    for voice in voices {
        let gain = strength(voice) / strength(sound)
        let mix = zip(voice, repeated(sound, count: voice.count)).map { $0 + $1 * gain }
        mixes += 1
        if await NoiseGate.read(mix).isNoise { lost += 1 }
    }
}
print("       \(discarded) de \(sounds.count) sons descartados; \(lost) de \(mixes) falas com barulho perdidas")
check(discarded > 0, "algum barulho é descartado")
check(lost == 0, "fala com barulho da mesma força é mantida")

/// Ruído suave que sobe e desce, parecido com respiração.
var seed: UInt64 = 7
var smooth: Float = 0
let breath = (0..<48_000).map { index -> Float in
    seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
    smooth += (Float(seed >> 40) / Float(1 << 24) * 2 - 1 - smooth) * 0.4
    return smooth * 0.05 * abs(sin(Float(index) / 16_000 * .pi / 1.5))
}
let quiet = await NoiseGate.read(breath)
print("       respiração imitada: voz \(quiet.voice), som \(quiet.soundName ?? "-"), barulho \(quiet.isNoise)")
check(quiet.hasNoVoice, "sopro não tem voz, então um \"Sim.\" inventado é descartado")
check(!quiet.isClearVoice, "sopro não é voz clara, então \"obrigado\" inventado é descartado")
