import SwiftUI

@main
struct TranscreveApp: App {
    @State private var store = TranscriptionStore()

    init() {
        // Um modelo que saiu do app volta para o recomendado.
        let saved = UserDefaults.standard.string(forKey: "modelo")
        if let saved, SpeechModel(rawValue: saved) == nil { UserDefaults.standard.removeObject(forKey: "modelo") }
    }

    var body: some Scene {
        WindowGroup {
            TranscriptView()
                .environment(store)
        }
    }
}
