// Testa o motor novo da Apple no Mac, com o mesmo código do app.
// Uso: apple FrasesTeste.txt pasta-com-1.aiff-2.aiff...
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let phrases = try String(contentsOfFile: CommandLine.arguments[1], encoding: .utf8).split(separator: "\n").map(String.init)
let folder = URL(filePath: CommandLine.arguments[2])
let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!

func load(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let source = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: source)
    let ratio = 16_000 / file.processingFormat.sampleRate
    let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * ratio) + 256)!
    var isDone = false
    AVAudioConverter(from: file.processingFormat, to: format)!.convert(to: output, error: nil) { _, status in
        status.pointee = isDone ? .endOfStream : .haveData
        defer { isDone = true }
        return isDone ? nil : source
    }
    return Array(UnsafeBufferPointer(start: output.floatChannelData![0], count: Int(output.frameLength)))
}

// Variações do motor: perto, raro, solto e log, separados por vírgula.
let variants = CommandLine.arguments.dropFirst(3).first?.split(separator: ",") ?? []
NewAppleTranscriber.tuning.allowsDictation = true
NewAppleTranscriber.tuning.isFarField = !variants.contains("perto")
NewAppleTranscriber.tuning.finalizesOften = !variants.contains("raro")
NewAppleTranscriber.tuning.forcesEnd = !variants.contains("solto")
if variants.contains("log") { NewAppleTranscriber.tuning.log = { print("       . \($0)") } }
let recognizer = NewAppleTranscriber()
do {
    try await recognizer.prepare { _ in }
} catch {
    print("O motor não abriu neste Mac: \(error)")
    exit(1)
}
print("Motor: \(recognizer.detail)")
var partials = 0
recognizer.onText = { _ in partials += 1 }
recognizer.start()

var segmenter = SpeechSegmenter()
var wrong = 0, total = 0
for (index, phrase) in phrases.enumerated() {
    let sound = try load(folder.appending(path: "\(index + 1).aiff")) + [Float](repeating: 0, count: 24_000)
    var ids: [Int] = []
    let clock = ContinuousClock()
    var next = clock.now
    // No ritmo real, com um chiado leve, como o microfone faria.
    for start in stride(from: 0, to: sound.count - 1_599, by: 1_600) {
        let samples = sound[start..<start + 1_600].map { $0 + Float.random(in: -0.0005...0.0005) }
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_600)!
        buffer.frameLength = 1_600
        for (place, sample) in samples.enumerated() { buffer.floatChannelData![0][place] = sample }
        recognizer.receiver(buffer)
        for case .finished in segmenter.push(samples) {
            if let id = recognizer.handOverUtterance() { ids.append(id) }
        }
        next += .milliseconds(100)
        try await clock.sleep(until: next)
    }
    let began = clock.now
    var texts: [String] = []
    for id in ids { texts.append(await recognizer.finalText(of: id)) }
    let got = texts.joined(separator: " ")
    let errors = QualityScore.errors(expected: phrase, got: got)
    wrong += errors
    total += QualityScore.words(phrase).count
    print("[\(errors) erros, \(ids.count) falas, espera \(clock.now - began)] \(phrase)\n     saiu: \(got.isEmpty ? "(nada)" : got)")
}
recognizer.stop()
print("Palavras certas: \(100 - 100 * wrong / max(total, 1))% (\(wrong) erros em \(total)), \(partials) atualizações ao vivo, ouvindo até o fim: \(partials > 0)")
exit(partials > 0 && wrong * 2 < total ? 0 : 1)
