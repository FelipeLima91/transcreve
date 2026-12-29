import Foundation
import WhisperKit

/// Quem escreve o texto final: um modelo do Whisper ou o próprio iPhone.
enum SpeechModel: String, CaseIterable, Identifiable {
    case large = "openai_whisper-large-v3-v20240930_626MB"
    case small = "openai_whisper-small"
    case base = "openai_whisper-base"
    /// Motor da Apple que chegou no iOS 26, sem Whisper.
    case appleNew = "apple-novo"
    /// Motor antigo da Apple, o mesmo do ditado, sem Whisper.
    case apple

    var id: String { rawValue }

    var name: String {
        switch self {
        case .large: "Mais preciso (Large v3 Turbo)"
        case .small: "Equilibrado (Small)"
        case .base: "Mais rápido (Base)"
        case .appleNew: "Apple novo, sem Whisper"
        case .apple: "Apple antigo, sem Whisper"
        }
    }

    /// Modelos que o WhisperKit indica como compatíveis com este aparelho,
    /// mais os da Apple.
    static var compatible: [SpeechModel] {
        let supported = WhisperKit.recommendedModels().supported
        let matches = allCases.filter { supported.contains($0.rawValue) }
        return (matches.isEmpty ? [.base] : matches) + appleOnly
    }

    /// Sem Whisper: o texto da Apple já é o final.
    var isApple: Bool { self == .apple || self == .appleNew }

    static var appleOnly: [SpeechModel] {
        #if compiler(>=6.2)
        if #available(iOS 26, *) { return [.appleNew, .apple] }
        #endif
        return [.apple]
    }

    static var recommended: SpeechModel { compatible[0] }
}

/// Baixa o modelo uma vez, guarda no iPhone e transcreve sem internet.
final class SpeechEngine: @unchecked Sendable {
    struct Output {
        let text: String
        let isUncertain: Bool
    }

    private let whisper: WhisperKit

    private init(whisper: WhisperKit) {
        self.whisper = whisper
    }

    static func load(
        _ model: SpeechModel,
        onDownload: @escaping @Sendable (Double) -> Void,
        onPrepare: @escaping @Sendable () -> Void
    ) async throws -> SpeechEngine {
        let base = try storageFolder()
        let downloadedKey = "modelo-baixado-\(model.rawValue)"
        var folder = base.appending(path: "models/argmaxinc/whisperkit-coreml/\(model.rawValue)")

        let isDownloaded = UserDefaults.standard.bool(forKey: downloadedKey)
            && FileManager.default.fileExists(atPath: folder.path)
        if !isDownloaded {
            folder = try await WhisperKit.download(variant: model.rawValue, downloadBase: base) { progress in
                onDownload(progress.fractionCompleted)
            }
            UserDefaults.standard.set(true, forKey: downloadedKey)
        }

        onPrepare()
        let whisper = try await WhisperKit(WhisperKitConfig(
            downloadBase: base,
            modelFolder: folder.path,
            tokenizerFolder: base,
            verbose: false,
            prewarm: true,
            load: true,
            download: false
        ))
        return SpeechEngine(whisper: whisper)
    }

    /// `hint` são palavras que o modelo deve acertar.
    func transcribe(_ samples: [Float], retries: Bool, hint: String?) async throws -> Output {
        if let hint, let tokens = whisper.tokenizer?.encode(text: " " + hint) {
            let output = try await transcribe(samples, retries: retries, prompt: tokens)
            // Com a dica o modelo às vezes se cala ou só repete a lista.
            if !output.text.isEmpty, !output.text.localizedCaseInsensitiveContains(String(hint.dropLast())) {
                return output
            }
        }
        return try await transcribe(samples, retries: retries, prompt: nil)
    }

    private func transcribe(_ samples: [Float], retries: Bool, prompt: [Int]?) async throws -> Output {
        let options = DecodingOptions(
            task: .transcribe,
            language: "pt",
            temperatureFallbackCount: retries ? 2 : 0,
            usePrefillPrompt: true,
            detectLanguage: false,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            promptTokens: prompt
        )
        let results: [TranscriptionResult] = try await whisper.transcribe(audioArray: samples, decodeOptions: options)
        let segments = results.flatMap(\.segments)
        let text = results
            .map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !Self.isSubtitleCredit(text), !GhostText.isAnnotation(text) else { return Output(text: "", isUncertain: false) }
        let confidence = segments.map(\.avgLogprob).min() ?? 0
        return Output(text: text, isUncertain: confidence < -0.8)
    }

    /// O Whisper às vezes inventa créditos de legenda quando só há ruído.
    /// Só frases curtas e inconfundíveis são descartadas, para nunca
    /// esconder algo que alguém realmente disse.
    private static func isSubtitleCredit(_ text: String) -> Bool {
        let normalized = text.lowercased()
        guard normalized.count < 80 else { return false }
        return ["amara.org", "legendas pela comunidade", "legenda adriana zanotto"]
            .contains { normalized.contains($0) }
    }

    private static func storageFolder() throws -> URL {
        var folder = try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appending(path: "Modelos")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // O modelo pode ser baixado de novo, então não ocupa o backup do iCloud.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? folder.setResourceValues(values)
        return folder
    }
}
