import Foundation

/// Compara o que foi dito com o que foi escrito, palavra por palavra.
enum QualityScore {
    /// Erros são palavras trocadas, que faltaram ou que sobraram.
    static func errors(expected: String, got: String) -> Int {
        let first = words(expected), second = words(got)
        guard !first.isEmpty else { return second.count }
        var row = Array(0...second.count)
        for (i, word) in first.enumerated() {
            var diagonal = row[0]
            row[0] = i + 1
            for (j, other) in second.enumerated() {
                let cost = min(diagonal + (word == other ? 0 : 1), row[j] + 1, row[j + 1] + 1)
                diagonal = row[j + 1]
                row[j + 1] = cost
            }
        }
        return row[second.count]
    }

    /// Porcentagem de palavras certas de um texto inteiro. Serve para dar a
    /// mesma nota ao Transcreve e a qualquer outro app.
    static func accuracy(expected: String, got: String) -> Double {
        let total = words(expected).count
        guard total > 0 else { return 0 }
        return max(0, 100 - 100 * Double(errors(expected: expected, got: got)) / Double(total))
    }

    /// Ignora pontuação e maiúsculas, e trata "35" igual a "trinta e cinco".
    static func words(_ text: String) -> [String] {
        var text = text.lowercased()
        for (pattern, replacement) in [
            ("(\\d),00\\b", "$1"), ("r\\$\\s*(\\d+)", "$1 reais"),
            ("(\\d+)\\s*h(00)?\\b", "$1 horas"), ("(\\d+):00\\b", "$1 horas"),
        ] {
            text = text.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        let speller = NumberFormatter()
        speller.locale = Locale(identifier: "pt_BR")
        speller.numberStyle = .spellOut
        return text.split { !$0.isLetter && !$0.isNumber }.flatMap { word -> [String] in
            guard let number = Int(word), let spelled = speller.string(from: NSNumber(value: number)) else {
                return [String(word)]
            }
            return spelled.lowercased().split { !$0.isLetter }.map(String.init)
        }
        .map { ["duas": "dois", "uma": "um", "hmm": "hum", "hm": "hum"][$0] ?? $0 }
    }
}
