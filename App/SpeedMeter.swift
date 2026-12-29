import Foundation

/// Mede quanto o texto demora para aparecer. Guarda só tempos, nunca o que
/// foi dito, e apenas enquanto o app está aberto.
struct SpeedMeter {
    /// Últimas medidas de um tipo, em segundos.
    struct Series {
        static let limit = 20
        private(set) var values: [Double] = []

        mutating func add(_ seconds: Double) {
            values.append(max(seconds, 0))
            if values.count > Self.limit { values.removeFirst() }
        }

        /// Valor do meio: uma fala muito lenta não distorce o resultado.
        var typical: Double? {
            guard !values.isEmpty else { return nil }
            let sorted = values.sorted()
            let middle = sorted.count / 2
            return sorted.count.isMultiple(of: 2) ? (sorted[middle - 1] + sorted[middle]) / 2 : sorted[middle]
        }
    }

    /// Do começo da voz até as primeiras palavras na tela.
    var firstWords = Series()
    /// Do fim da voz até o texto final na tela.
    var finalText = Series()
    /// Tempo que o Whisper levou para transcrever.
    var model = Series()

    var isEmpty: Bool { firstWords.values.isEmpty && finalText.values.isEmpty && model.values.isEmpty }
}

/// O que pode estar deixando o texto lento.
enum PhoneLoad: Equatable {
    case normal
    /// O modelo não está dando conta das falas.
    case behind
    case hot
    case veryHot

    var isHot: Bool { self == .hot || self == .veryHot }
}

/// Decide quando avisar que o iPhone está sobrecarregado, sem piscar.
struct LoadMonitor {
    /// Atraso que liga o aviso e atraso que permite desligar, em segundos.
    static let behindAfter = 4.0
    static let recoveredBelow = 2.0
    /// Tempo mínimo do aviso na tela, para dar para ler.
    static let minimumDisplay = 4.0

    private(set) var load = PhoneLoad.normal
    private var changedAt = Date.distantPast

    /// `delay` é há quanto tempo a fala mais antiga espera pelo texto final.
    mutating func update(delay: Double, heat: ProcessInfo.ThermalState, now: Date = Date()) {
        let next: PhoneLoad
        switch heat {
        case .critical: next = .veryHot
        case .serious: next = .hot
        default:
            let limit = load == .behind ? Self.recoveredBelow : Self.behindAfter
            next = delay > limit ? .behind : .normal
        }
        guard next != load else { return }
        if next == .normal, now.timeIntervalSince(changedAt) < Self.minimumDisplay { return }
        load = next
        changedAt = now
    }
}

/// Com o iPhone quente, o Whisper trabalha menos vezes. Ele gasta quase o
/// mesmo com uma fala curta ou com várias juntas, então vale esperar juntar.
/// O texto que apareceu na hora continua na tela enquanto isso.
enum HeatSaver {
    static let enoughAudio = 15.0
    static let longestWait = 12.0

    /// `queued` é quanto áudio espera e `waiting`, há quanto tempo, em segundos.
    static func shouldWait(queued: Double, waiting: Double) -> Bool {
        queued < enoughAudio && waiting < longestWait
    }
}
