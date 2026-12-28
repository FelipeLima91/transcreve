import SwiftUI

/// Escreve a resposta, mostra em letra enorme e lê em voz alta.
struct ReplyView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("vibrar") private var vibrates = true
    @FocusState private var isTyping: Bool
    @State private var text = ""
    @State private var isShowing = false
    @State private var player = VoicePlayer()
    @State private var resumesListening = false
    @State private var speechFailed = false

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Deixa claro quem está usando o som: o microfone ou o alto-falante.
    private var status: ListeningStatus {
        if player.isSpeaking {
            return ListeningStatus(
                tone: .speaking, symbol: "speaker.wave.3.fill", title: "iPhone falando",
                detail: resumesListening ? "Depois volta a ouvir sozinho" : "Microfone desligado"
            )
        }
        var status = store.status
        if store.phase == .ready { status.detail = "Só mostra e fala o seu texto" }
        return status
    }

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(status: status) {
                HeaderButton(symbol: "xmark", label: "Fechar") { dismiss() }
            }
            if isShowing { shownText } else { editor }
            bottomBar
        }
        .background(Brand.background.ignoresSafeArea())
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
        #if DEBUG
        .onAppear {
            guard TranscriptionStore.demo != nil else { return }
            text = "Quero sim! Pode me buscar às uma e meia?"
            isShowing = TranscriptionStore.demo != "responder"
            if TranscriptionStore.demo == "responder-falando" { speak() }
        }
        #endif
    }

    private var editor: some View {
        TextField("Escreva aqui", text: $text, axis: .vertical)
            .font(.system(size: 40, weight: .bold))
            .focused($isTyping)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding()
            .contentShape(Rectangle())
            .onTapGesture { isTyping = true }
            .onAppear { isTyping = true }
            .overlay(alignment: .bottomTrailing) {
                if !text.isEmpty {
                    Button { text = "" } label: {
                        Label("Limpar", systemImage: "xmark.circle.fill")
                            .font(.headline)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .background(Brand.surface, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal)
                }
            }
    }

    /// Usa a maior letra que couber na tela, para ler de longe.
    private var shownText: some View {
        ViewThatFits(in: .vertical) {
            ForEach([84.0, 68, 54, 42], id: \.self) { size in shown(size) }
            ScrollView { shown(42) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { isShowing = false }
    }

    private func shown(_ size: Double) -> some View {
        Text(text)
            .font(.system(size: size, weight: .bold))
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
    }

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button { isShowing.toggle() } label: {
                Label(
                    isShowing ? "Editar" : "Mostrar",
                    systemImage: isShowing ? "pencil" : "arrow.up.left.and.arrow.down.right"
                )
            }
            .buttonStyle(.brand(.text))
            .disabled(isBlank && !isShowing)

            Button {
                if player.isSpeaking { player.stop() } else { speak() }
            } label: {
                Label(
                    player.isSpeaking ? "Parar" : "Falar",
                    systemImage: player.isSpeaking ? "stop.fill" : "speaker.wave.2.fill"
                )
            }
            .buttonStyle(.brand(player.isSpeaking ? .quiet : .sound))
            .disabled(isBlank && !player.isSpeaking)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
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
