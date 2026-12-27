import SwiftUI

@main
struct TranscreveApp: App {
    @State private var store = TranscriptionStore()

    var body: some Scene {
        WindowGroup {
            TranscriptView()
                .environment(store)
        }
    }
}
