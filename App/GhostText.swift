import Foundation

/// Frases que o Whisper costuma inventar quando só há respiração ou ruído.
/// Sozinhas não provam nada: alguém pode mesmo ter dito "obrigado". Por isso
/// só contam quando o áudio também não parece voz.
enum GhostText {
    private static let phrases = [
        "obrigado por assistir", "obrigada por assistir", "muito obrigado", "muito obrigada",
        "obrigado", "obrigada", "tchau", "valeu", "amém", "até a próxima", "até mais", "e aí",
        "inscreva-se no canal", "se inscreva no canal", "um beijo", "beijos", "música",
    ].map(words).sorted { $0.count > $1.count }

    /// Anotações como "[MÚSICA]" ou "(risos)", que ninguém falou.
    static func isAnnotation(_ text: String) -> Bool {
        let rest = text.replacingOccurrences(of: "\\[[^\\]]*\\]|\\([^)]*\\)|[♪♫*]", with: "", options: .regularExpression)
        return !text.isEmpty && words(rest).isEmpty
    }

    /// Uma ou duas palavras, como o "Sim." que o motor da Apple inventa num sopro.
    static func isShort(_ text: String) -> Bool { (1...2).contains(words(text).count) }

    /// O texto é feito só dessas frases, repetidas ou não.
    static func isSuspicious(_ text: String) -> Bool {
        var rest = words(text)[...]
        guard !rest.isEmpty else { return false }
        while !rest.isEmpty {
            guard let phrase = phrases.first(where: { rest.starts(with: $0) }) else { return false }
            rest = rest.dropFirst(phrase.count)
        }
        return true
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
