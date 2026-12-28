import Foundation

/// Separa o áudio contínuo (16 kHz, mono) em falas, usando a energia do som.
/// Não depende de iOS, então pode ser testado em linha de comando.
struct SpeechSegmenter {
    enum Event {
        case started
        case finished([Float])
    }

    static let sampleRate = 16_000
    static let frameSize = 1_600 // 100 ms
    static let frameDuration = Double(frameSize) / Double(sampleRate)

    /// Quanto a voz precisa estar acima do ruído de fundo, em dB.
    var marginDB: Float = 9
    /// Abaixo disso é sempre tratado como silêncio.
    var minimumDB: Float = -58
    /// Quadros de silêncio que encerram uma fala (8 = 0,8 s).
    var silenceFramesToEnd = 8
    /// Quadros com voz necessários para aceitar a fala (2 = 0,2 s).
    var minimumVoicedFrames = 2
    /// Limite do Whisper é 30 s por janela; cortamos antes.
    var maximumFrames = 250
    private let preRollFrames = 4
    /// Fala longa é cortada no ponto mais baixo destes últimos quadros.
    private let splitFrames = 40

    private(set) var isSpeaking = false
    private(set) var current: [Float] = []

    private var leftover: [Float] = []
    private var preRoll: [[Float]] = []
    private var levels: [Float] = []
    private var noiseFloor: Float?
    private var silentFrames = 0
    private var voicedFrames = 0

    mutating func push(_ samples: [Float]) -> [Event] {
        leftover.append(contentsOf: samples)
        var events: [Event] = []
        var offset = 0
        while leftover.count - offset >= Self.frameSize {
            let frame = Array(leftover[offset..<(offset + Self.frameSize)])
            offset += Self.frameSize
            process(frame, into: &events)
        }
        leftover.removeFirst(offset)
        return events
    }

    /// Encerra a fala em andamento (usado ao pausar).
    mutating func flush() -> [Event] {
        guard isSpeaking else { return [] }
        current.append(contentsOf: leftover)
        leftover = []
        let result = voicedFrames >= minimumVoicedFrames ? current : []
        endUtterance()
        return [.finished(result)]
    }

    private mutating func process(_ frame: [Float], into events: inout [Event]) {
        let level = Self.decibels(frame)
        let floor = updateFloor(level)
        let voiced = level > minimumDB && level > floor + marginDB

        if !isSpeaking {
            preRoll.append(frame)
            if preRoll.count > preRollFrames { preRoll.removeFirst() }
            guard voiced else { return }
            isSpeaking = true
            current = preRoll.flatMap { $0 }
            levels = preRoll.map(Self.decibels)
            preRoll = []
            voicedFrames = 1
            silentFrames = 0
            events.append(.started)
            return
        }

        current.append(contentsOf: frame)
        levels.append(level)
        if voiced {
            voicedFrames += 1
            silentFrames = 0
        } else {
            silentFrames += 1
        }

        if silentFrames >= silenceFramesToEnd {
            let result = voicedFrames >= minimumVoicedFrames ? current : []
            endUtterance()
            events.append(.finished(result))
        } else if levels.count >= maximumFrames {
            splitAtQuietestPoint(into: &events)
        }
    }

    /// Fala longa sem pausa: corta no ponto mais baixo dos últimos 4 s
    /// e continua a partir dali, sem perder áudio.
    private mutating func splitAtQuietestPoint(into events: inout [Event]) {
        let start = levels.count - splitFrames
        let cut = (start..<levels.count).min { levels[$0] < levels[$1] } ?? levels.count - 1
        let sampleCut = cut * Self.frameSize
        events.append(.finished(Array(current[..<sampleCut])))
        current = Array(current[sampleCut...])
        levels = Array(levels[cut...])
        voicedFrames = max(minimumVoicedFrames, 1)
    }

    private mutating func endUtterance() {
        isSpeaking = false
        current = []
        levels = []
        preRoll = []
        silentFrames = 0
        voicedFrames = 0
    }

    /// O ruído de fundo cai na hora e sobe devagar, para se adaptar a
    /// ventilador, rua etc. Durante a fala sobe bem mais devagar, para
    /// não confundir uma pessoa que fala muito com ruído.
    private mutating func updateFloor(_ level: Float) -> Float {
        guard let previous = noiseFloor else {
            let initial = min(level, -45)
            noiseFloor = initial
            return initial
        }
        let updated = level < previous ? max(level, -80) : min(previous + (isSpeaking ? 0.04 : 0.1), level)
        noiseFloor = updated
        return updated
    }

    /// Tão longa que pode ter sido cortada no meio, sem pausa no fim.
    func mayBeSplit(_ samples: [Float]) -> Bool {
        samples.count >= (maximumFrames - splitFrames) * Self.frameSize
    }

    /// Quantas falas da fila cabem juntas em uma janela do Whisper.
    static func batchCount(of lengths: [Int]) -> Int {
        var total = 0
        var count = 0
        for length in lengths {
            total += length
            if count > 0, total > 28 * sampleRate { break }
            count += 1
        }
        return count
    }

    static func decibels(_ frame: [Float]) -> Float {
        guard !frame.isEmpty else { return -100 }
        var sum: Float = 0
        for sample in frame { sum += sample * sample }
        return 10 * log10(max(sum / Float(frame.count), 1e-10))
    }
}
