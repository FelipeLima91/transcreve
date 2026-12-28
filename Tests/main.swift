import Foundation

func tone(_ seconds: Double, _ amplitude: Float) -> [Float] {
    (0..<Int(seconds * 16_000)).map { amplitude * sin(Float($0) * 0.08) }
}

func run(_ audio: [Float]) -> (started: Int, finished: [[Float]]) {
    var segmenter = SpeechSegmenter()
    var started = 0
    var finished: [[Float]] = []
    var index = 0
    func handle(_ events: [SpeechSegmenter.Event]) {
        for event in events {
            switch event {
            case .started: started += 1
            case .finished(let samples): finished.append(samples)
            }
        }
    }
    while index < audio.count {
        let end = min(index + 1_111, audio.count)
        handle(segmenter.push(Array(audio[index..<end])))
        index = end
    }
    handle(segmenter.flush())
    return (started, finished)
}

func check(_ condition: Bool, _ name: String) {
    print(condition ? "ok     \(name)" : "FALHOU \(name)")
    if !condition { exit(1) }
}

let quiet: Float = 0.001
let voice: Float = 0.1

check(run(tone(5, quiet)).started == 0, "silêncio não gera fala")

let two = run(tone(1, quiet) + tone(2, voice) + tone(1.5, quiet) + tone(1, voice) + tone(1.5, quiet))
check(two.started == 2 && two.finished.count == 2, "duas falas separadas por pausa")

let short = run(tone(1, quiet) + tone(0.4, voice) + tone(1.5, quiet))
check(short.finished.count == 1 && !short.finished[0].isEmpty, "resposta curta (sim, não) é mantida")

let long = run(tone(1, quiet) + tone(60, voice) + tone(1.5, quiet))
check(long.finished.count >= 3, "fala longa é dividida")
check(long.finished.allSatisfy { $0.count <= 25 * 16_000 }, "nenhum trecho passa de 25 s")
check(long.finished.reduce(0) { $0 + $1.count } >= 60 * 16_000, "nenhum áudio se perde na divisão")

let fan = run(tone(1, quiet) + tone(60, 0.012) + tone(3, 0.012) + tone(2, voice) + tone(2, 0.012))
check(fan.finished.last.map { !$0.isEmpty } ?? false, "voz é detectada com ventilador ligado")

let pause = run(tone(1, quiet) + tone(1, voice))
check(pause.finished.count == 1, "pausar encerra a fala em andamento")

let second = 16_000
check(SpeechSegmenter.batchCount(of: []) == 0, "fila vazia não junta nada")
check(SpeechSegmenter.batchCount(of: [3 * second]) == 1, "fala sozinha não espera outra")
check(SpeechSegmenter.batchCount(of: Array(repeating: 5 * second, count: 8)) == 5, "fila acumulada é juntada até 28 s")
check(SpeechSegmenter.batchCount(of: [25 * second, 5 * second]) == 1, "junção não passa do limite do Whisper")

let spoken = Date(timeIntervalSince1970: 1_000_000)
let line = TranscriptLine(date: spoken, text: "oi", isUncertain: false)
check(!line.isExpired(at: spoken.addingTimeInterval(48 * 3_600 - 1)), "fala é mantida antes de 48 horas")
check(line.isExpired(at: spoken.addingTimeInterval(48 * 3_600)), "fala expira com 48 horas")
let saved = try JSONDecoder().decode(TranscriptLine.self, from: JSONEncoder().encode(line))
check(saved == line, "data da fala é salva e lida de volta")
