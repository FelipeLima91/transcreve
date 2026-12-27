import Foundation

struct TranscriptLine: Identifiable, Codable, Equatable {
    /// Tempo que cada fala fica guardada: 48 horas.
    static let lifetime: TimeInterval = 48 * 60 * 60

    var id = UUID()
    var date = Date()
    let text: String
    let isUncertain: Bool

    func isExpired(at now: Date = Date()) -> Bool {
        now.timeIntervalSince(date) >= Self.lifetime
    }
}
