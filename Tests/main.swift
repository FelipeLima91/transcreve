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

let splitter = SpeechSegmenter()
check(!splitter.mayBeSplit(tone(20, voice)) && long.finished.dropLast().allSatisfy(splitter.mayBeSplit), "fala cortada não entra na medida")

var series = SpeedMeter.Series()
check(series.typical == nil, "sem fala não há medida")
for value in [1.0, 9, 2] { series.add(value) }
check(series.typical == 2, "uma fala lenta não distorce a medida")
for _ in 0..<30 { series.add(5) }
check(series.values.count == SpeedMeter.Series.limit && series.typical == 5, "só as últimas falas contam")

var monitor = LoadMonitor()
let zero = Date(timeIntervalSince1970: 0)
monitor.update(delay: 3, heat: .nominal, now: zero)
check(monitor.load == .normal, "atraso pequeno não avisa")
monitor.update(delay: 5, heat: .nominal, now: zero)
check(monitor.load == .behind, "atraso grande avisa")
monitor.update(delay: 0, heat: .nominal, now: zero.addingTimeInterval(1))
check(monitor.load == .behind, "aviso não pisca")
monitor.update(delay: 3, heat: .nominal, now: zero.addingTimeInterval(9))
check(monitor.load == .behind, "aviso fica enquanto ainda há atraso")
monitor.update(delay: 0, heat: .fair, now: zero.addingTimeInterval(10))
check(monitor.load == .normal, "aviso some quando o texto alcança a conversa")
monitor.update(delay: 9, heat: .serious, now: zero.addingTimeInterval(11))
check(monitor.load == .hot, "calor é avisado antes do atraso")

check(HeatSaver.shouldWait(queued: 3, waiting: 1), "iPhone quente junta falas curtas")
check(!HeatSaver.shouldWait(queued: 16, waiting: 1), "iPhone quente não espera com bastante áudio")
check(!HeatSaver.shouldWait(queued: 3, waiting: 12), "iPhone quente não segura o texto para sempre")

check(QualityScore.errors(expected: "Oi, tudo bem?", got: "oi tudo bem") == 0, "pontuação não conta como erro")
check(QualityScore.errors(expected: "São trinta e cinco reais.", got: "São R$ 35") == 0, "número em algarismos não é erro")
check(QualityScore.errors(expected: "às duas horas", got: "às 2h") == 0, "hora abreviada não é erro")
check(QualityScore.errors(expected: "às duas horas", got: "às 2h00.") == 0, "2h00 não é erro")
check(QualityScore.errors(expected: "São trinta e cinco reais, no dinheiro", got: "São R$ 35,00, no dinheiro") == 0, "R$ 35,00 não é erro")
check(GhostText.isShort("Sim.") && !GhostText.isShort("Fica na rua Aurora.") && !GhostText.isShort(""), "texto curto é só uma ou duas palavras")
check(QualityScore.errors(expected: "leve um casaco", got: "leve casaco azul") == 2, "palavras trocadas e faltando são erros")
check(QualityScore.errors(expected: "sim", got: "") == 1 && QualityScore.errors(expected: "", got: "obrigado") == 1, "texto vazio ou inventado é erro")

check(QualityScore.accuracy(expected: "leve o seu casaco", got: "leve o seu") == 75, "nota de um texto inteiro")

check(GhostText.isAnnotation("[MÚSICA]") && GhostText.isAnnotation("(risos) ♪"), "anotação não é fala")
check(!GhostText.isAnnotation("Oi (risos)") && !GhostText.isAnnotation("Música"), "fala com anotação continua")

check(GhostText.isSuspicious("Obrigado."), "\"obrigado\" sozinho é suspeito")
check(GhostText.isSuspicious("Obrigado. Obrigado! Muito obrigado."), "\"obrigado\" repetido é suspeito")
check(!GhostText.isSuspicious("Obrigado, doutor."), "\"obrigado\" numa frase não é suspeito")
check(["Hum.", "Sim.", "Não.", "Oi!", ""].allSatisfy { !GhostText.isSuspicious($0) }, "\"hum\", \"sim\" e \"não\" nunca são suspeitos")

var vocabulary = Vocabulary()
check(vocabulary.hint == nil && vocabulary.corrected("oi") == "oi", "vocabulário vazio não muda nada")
check(!Vocabulary.isEcho("Fica na rua Aurora.", of: "Aurora."), "dica com uma palavra não é descartada")
check(Vocabulary.isEcho("Aurora, Dra. Helena.", of: "Aurora, Dra. Helena."), "dica repetida com várias palavras é detectada")
check(!Vocabulary.isEcho("Fica na rua Aurora.", of: "Aurora, Dra. Helena."), "frase com uma palavra da lista não é repetição")
vocabulary.addCorrection(wrong: "elena", right: "Helena")
vocabulary.addCorrection(wrong: "são", right: "são")
vocabulary.addCorrection(wrong: "ana", right: "Anna")
vocabulary.addCorrection(wrong: "ana maria", right: "Ana Maria")
vocabulary.addCorrection(wrong: "c++", right: "cê")
check(vocabulary.corrections.count == 4, "correção que não muda nada é ignorada")
check(vocabulary.corrected("A Elena, elena!") == "A Helena, Helena!", "correção ignora maiúsculas")
check(vocabulary.corrected("banana e anatomia") == "banana e anatomia", "correção troca só palavras inteiras")
check(vocabulary.corrected("ana maria e ana") == "Ana Maria e Anna", "a expressão mais longa vale primeiro")
check(vocabulary.corrected("C++ é bom") == "Cê é bom", "símbolos não quebram a correção")
vocabulary.addCorrection(wrong: "Elena", right: "Helen")
check(vocabulary.corrected("elena") == "Helen", "correção repetida substitui a antiga")
for number in 0..<30 { vocabulary.addWord(" palavra\(number) ") }
vocabulary.addWord("PALAVRA1")
check(vocabulary.words.count == Vocabulary.maximumWords && vocabulary.words[0] == "palavra0", "lista de palavras tem limite")

let spoken = Date(timeIntervalSince1970: 1_000_000)
let line = TranscriptLine(date: spoken, text: "oi", isUncertain: false)
check(!line.isExpired(at: spoken.addingTimeInterval(48 * 3_600 - 1)), "fala é mantida antes de 48 horas")
check(line.isExpired(at: spoken.addingTimeInterval(48 * 3_600)), "fala expira com 48 horas")
let saved = try JSONDecoder().decode(TranscriptLine.self, from: JSONEncoder().encode(line))
check(saved == line, "data da fala é salva e lida de volta")
