import SwiftUI

struct TranscriptView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL

    @AppStorage("modelo") private var modelID = SpeechModel.recommended.rawValue
    @AppStorage("tamanhoLetra") private var fontSize = 32.0
    @AppStorage("altoContraste") private var highContrast = true
    @AppStorage("vibrar") private var vibrates = true

    @State private var showsSettings = false
    @State private var showsReply = false
    @State private var showsExport = false
    @State private var confirmsClear = false
    @State private var followsText = true

    private var model: SpeechModel { SpeechModel(rawValue: modelID) ?? .recommended }
    private var isListening: Bool { store.phase == .listening }

    var body: some View {
        VStack(spacing: 0) {
            topBar
            if let notice = store.notice { noticeBar(notice) }
            content
            bottomBar
        }
        .background(Color(.systemBackground))
        .preferredColorScheme(highContrast ? .dark : nil)
        .task(id: modelID) { await store.load(model) }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                store.removeExpired()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.removeExpired() }
            if phase == .background, isListening {
                store.pause()
                store.notice = "A escuta foi pausada quando você saiu do app."
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(
                modelID: $modelID, fontSize: $fontSize,
                highContrast: $highContrast, vibrates: $vibrates
            )
        }
        .sheet(isPresented: $showsExport) { ExportView() }
        .fullScreenCover(isPresented: $showsReply) { ReplyView() }
        .confirmationDialog("Apagar toda a conversa?", isPresented: $confirmsClear, titleVisibility: .visible) {
            Button("Apagar", role: .destructive) { store.clear() }
        }
    }

    // MARK: Topo

    private var topBar: some View {
        HStack(spacing: 4) {
            status
            Spacer()
            if !store.lines.isEmpty {
                Button { showsExport = true } label: { icon("square.and.arrow.up") }
                    .accessibilityLabel("Salvar ou copiar conversa")
                Button { confirmsClear = true } label: { icon("trash") }
                    .accessibilityLabel("Apagar conversa")
            }
            Button { showsSettings = true } label: { icon("gearshape") }
                .accessibilityLabel("Ajustes")
        }
        .padding(.horizontal)
        .padding(.vertical, 4)
    }

    private var statusText: (title: String, symbol: String) {
        switch store.phase {
        case .listening:
            return store.isHearingVoice ? ("Voz detectada", "waveform") : ("Ouvindo", "ear")
        case .ready:
            return ("Pausado", "pause.circle")
        case .downloading, .preparing:
            return ("Preparando", "arrow.down.circle")
        case .failed:
            return ("Erro", "exclamationmark.triangle")
        }
    }

    private var status: some View {
        Label(statusText.title, systemImage: statusText.symbol)
            .font(.headline)
            .foregroundStyle(store.isHearingVoice ? Color.accentColor : Color.primary)
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.title3)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }

    private func noticeBar(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.body.weight(.semibold))
            if store.needsMicrophonePermission, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Abrir Ajustes") { openURL(url) }
                    .buttonStyle(.bordered)
                    .tint(.black)
            }
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color.yellow)
    }

    // MARK: Texto

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .downloading(let fraction):
            loading("Baixando o modelo de voz", detail: "Só na primeira vez. Use Wi-Fi e deixe o app aberto.", value: fraction)
        case .preparing:
            loading("Preparando o modelo", detail: "Na primeira vez pode levar alguns minutos.", value: nil)
        case .failed(let message):
            ContentUnavailableView {
                Label("Algo deu errado", systemImage: "exclamationmark.triangle")
            } description: {
                Text(message)
            } actions: {
                Button("Tentar de novo") { Task { await store.load(model) } }
                    .buttonStyle(.borderedProminent)
            }
        case .ready, .listening:
            transcript
        }
    }

    private func loading(_ title: String, detail: String, value: Double?) -> some View {
        VStack(spacing: 16) {
            if let value {
                ProgressView(value: value)
                Text(value, format: .percent.precision(.fractionLength(0)))
                    .font(.title.monospacedDigit())
            } else {
                ProgressView().controlSize(.large)
            }
            Text(title).font(.title2.bold())
            Text(detail).foregroundStyle(.secondary)
        }
        .multilineTextAlignment(.center)
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: fontSize * 0.6) {
                    if store.lines.isEmpty, store.partial.isEmpty {
                        Text(isListening ? "Pode falar. O texto aparece aqui." : "Toque em Ouvir para começar.")
                            .font(.system(size: fontSize))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.lines) { line in
                        VStack(alignment: .leading, spacing: 4) {
                            Text(line.text)
                                .font(.system(size: fontSize, weight: .medium))
                                .textSelection(.enabled)
                            if line.isUncertain {
                                Label("Trecho incerto", systemImage: "questionmark.circle")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                    if !store.partial.isEmpty {
                        Text(store.partial + "…")
                            .font(.system(size: fontSize, weight: .medium))
                            .italic()
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true) // muda a cada segundo
                    }
                    Color.clear.frame(height: 1).id("fim")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            // Arrastar para reler desliga a rolagem automática.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in followsText = false })
            .onAppear { proxy.scrollTo("fim", anchor: .bottom) }
            .onChange(of: store.lines) { if followsText { proxy.scrollTo("fim", anchor: .bottom) } }
            .onChange(of: store.partial) { if followsText { proxy.scrollTo("fim", anchor: .bottom) } }
            .overlay(alignment: .bottom) {
                if !followsText, !store.lines.isEmpty {
                    Button {
                        followsText = true
                        proxy.scrollTo("fim", anchor: .bottom)
                    } label: {
                        Label("Ir para o final", systemImage: "arrow.down")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .padding(.bottom, 8)
                }
            }
        }
    }

    // MARK: Rodapé

    private var bottomBar: some View {
        HStack(spacing: 12) {
            Button {
                if isListening {
                    store.pause()
                } else {
                    followsText = true
                    Task { await store.start(vibrates: vibrates) }
                }
            } label: {
                Label(isListening ? "Pausar" : "Ouvir", systemImage: isListening ? "pause.fill" : "mic.fill")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
            .disabled(!isListening && store.phase != .ready)

            Button { showsReply = true } label: {
                Label("Responder", systemImage: "keyboard")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.bordered)
        }
        .font(.headline)
        .controlSize(.large)
        .padding()
    }
}
