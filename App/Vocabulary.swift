import Foundation

/// Palavras e correções cadastradas pela pessoa. Ficam só neste iPhone.
struct Vocabulary: Codable, Equatable {
    struct Correction: Codable, Equatable, Identifiable {
        var id = UUID()
        var wrong: String
        var right: String
    }

    /// Cada palavra da dica deixa o modelo um pouco mais lento.
    static let maximumWords = 20

    private(set) var words: [String] = []
    private(set) var corrections: [Correction] = []

    var canAddWord: Bool { words.count < Self.maximumWords }

    /// Texto entregue ao modelo antes da fala, para ele acertar os nomes.
    var hint: String? { words.isEmpty ? nil : words.joined(separator: ", ") + "." }

    /// Só trata como repetição da dica quando há uma lista de palavras;
    /// com uma palavra só, a pessoa pode realmente tê-la dito.
    static func isEcho(_ text: String, of hint: String) -> Bool {
        let list = hint.hasSuffix(".") ? String(hint.dropLast()) : hint
        return list.contains(", ") && text.localizedCaseInsensitiveContains(list)
    }

    mutating func addWord(_ text: String) {
        let word = Self.clean(text)
        guard !word.isEmpty, canAddWord, !words.contains(where: { Self.isSame($0, word) }) else { return }
        words.append(word)
    }

    mutating func removeWords(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) { words.remove(at: index) }
    }

    /// Cadastrar de novo o mesmo erro troca a correção antiga.
    mutating func addCorrection(wrong: String, right: String) {
        let wrong = Self.clean(wrong), right = Self.clean(right)
        guard !wrong.isEmpty, !right.isEmpty, wrong != right else { return }
        corrections.removeAll { Self.isSame($0.wrong, wrong) }
        corrections.append(Correction(wrong: wrong, right: right))
    }

    mutating func removeCorrections(at offsets: IndexSet) {
        for index in offsets.sorted(by: >) { corrections.remove(at: index) }
    }

    /// Troca só palavras inteiras, numa passada: uma correção não mexe no
    /// resultado de outra.
    func corrected(_ text: String) -> String {
        guard !corrections.isEmpty, !text.isEmpty else { return text }
        // A expressão mais longa vem primeiro: "São José" antes de "São".
        let options = corrections
            .sorted { $0.wrong.count > $1.wrong.count }
            .map { NSRegularExpression.escapedPattern(for: $0.wrong) }
            .joined(separator: "|")
        guard let regex = try? NSRegularExpression(
            pattern: "(?<![\\p{L}\\p{N}])(?:\(options))(?![\\p{L}\\p{N}])", options: .caseInsensitive
        ) else { return text }

        var result = text
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        for match in matches.reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            let found = String(result[range])
            guard var right = corrections.first(where: { Self.isSame($0.wrong, found) })?.right else { continue }
            // Mantém a maiúscula do começo da frase.
            if found.first?.isUppercase == true { right = right.prefix(1).uppercased() + right.dropFirst() }
            result.replaceSubrange(range, with: right)
        }
        return result
    }

    private static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isSame(_ first: String, _ second: String) -> Bool {
        first.compare(second, options: .caseInsensitive) == .orderedSame
    }
}
