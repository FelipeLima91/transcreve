import SwiftUI

/// Campo para digitar a resposta, mostrar em letra grande e ler em voz alta.
struct ReplyView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("vibrar") private var vibrates = true
    @FocusState private var isTyping: Bool
    @State private var text = ""
    @State private var player = VoicePlayer()
    @State private var resumesListening = false
    @State private var speechFailed = false

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        NavigationStack {
            TextField("Digite para mostrar", text: $text, axis: .vertical)
                .font(.system(size: 44, weight: .bold))
                .minimumScaleFactor(0.5)
                .focused($isTyping)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { isTyping = true }
                .onAppear { isTyping = true }
                .safeAreaInset(edge: .bottom) { speakButton }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fechar") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Limpar") { text = ""; isTyping = true }
                            .disabled(text.isEmpty)
                        Button("Mostrar") { isTyping = false }
                            .disabled(text.isEmpty || !isTyping)
                    }
                }
        }
        .onDisappear { player.stop() }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .background, player.isSpeaking else { return }
            if resumesListening {
                resumesListening = false
                store.notice = "A escuta foi pausada quando você saiu do app."
            }
            player.stop()
        }
        .alert("Não foi possível falar o texto", isPresented: $speechFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("O som pode estar em uso por outro app ou ligação. Tente de novo.")
        }
    }

    private var speakButton: some View {
        Button {
            if player.isSpeaking { player.stop() } else { speak() }
        } label: {
            Label(
                player.isSpeaking ? "Parar" : "Falar",
                systemImage: player.isSpeaking ? "stop.fill" : "speaker.wave.2.fill"
            )
            .frame(maxWidth: .infinity, minHeight: 36)
        }
        .font(.headline)
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(isBlank && !player.isSpeaking)
        .padding()
    }

    /// Pausa a escuta enquanto fala, para a voz do iPhone não virar transcrição.
    private func speak() {
        resumesListening = store.phase == .listening
        store.pause()
        do {
            try player.speak(text) { resumeListening() }
        } catch {
            speechFailed = true
            resumeListening()
        }
    }

    private func resumeListening() {
        guard resumesListening else { return }
        resumesListening = false
        Task { await store.start(vibrates: vibrates) }
    }
}
