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
    @State private var followsText = true

    private var model: SpeechModel { SpeechModel(rawValue: modelID) ?? .recommended }
    private var isListening: Bool { store.phase == .listening }

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(status: store.status) {
                if !store.lines.isEmpty {
                    HeaderButton(symbol: "square.and.arrow.up", label: "Salvar, copiar ou apagar conversa") {
                        showsExport = true
                    }
                }
                HeaderButton(symbol: "gearshape.fill", label: "Ajustes") { showsSettings = true }
            }
            if let notice = store.notice { noticeCard(notice) }
            content.frame(maxWidth: .infinity, maxHeight: .infinity)
            bottomBar
        }
        .background(Brand.background.ignoresSafeArea())
        .preferredColorScheme(highContrast ? .dark : nil)
        // Confirma pelo tato que o microfone ligou ou desligou.
        .sensoryFeedback(trigger: isListening) { _, isOn in isOn ? SensoryFeedback.success : SensoryFeedback.impact(weight: .medium) }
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
        #if DEBUG
        .onAppear {
            showsSettings = TranscriptionStore.demo == "ajustes"
            showsExport = TranscriptionStore.demo == "conversa"
            showsReply = TranscriptionStore.demo?.hasPrefix("responder") == true
        }
        #endif
    }

    private func noticeCard(_ text: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Label(text, systemImage: "exclamationmark.triangle.fill")
                    .font(.body.weight(.semibold))
                Spacer(minLength: 4)
                Button { store.notice = nil } label: {
                    Image(systemName: "xmark")
                        .font(.body.bold())
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(-10)
                .accessibilityLabel("Fechar aviso")
            }
            if store.needsMicrophonePermission, let url = URL(string: UIApplication.openSettingsURLString) {
                Button("Abrir Ajustes") { openURL(url) }
                    .buttonStyle(.bordered)
                    .tint(.black)
            }
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(Color(red: 1, green: 0.84, blue: 0.25), in: RoundedRectangle(cornerRadius: 20))
        .padding([.horizontal, .top])
    }

    // MARK: Meio

    @ViewBuilder
    private var content: some View {
        switch store.phase {
        case .downloading(let fraction):
            MessageView(
                title: "Baixando o modelo de voz",
                detail: "Só na primeira vez. Use Wi-Fi e deixe o app aberto."
            ) {
                VStack(spacing: 8) {
                    ProgressView(value: fraction).tint(Brand.sound)
                    Text(fraction, format: .percent.precision(.fractionLength(0)))
                        .font(.title.bold().monospacedDigit())
                }
                .frame(maxWidth: 320)
            }
        case .preparing:
            MessageView(
                title: "Preparando o modelo",
                detail: "Na primeira vez pode levar alguns minutos."
            ) {
                ProgressView().controlSize(.large)
            }
        case .failed(let message):
            MessageView(title: "Algo deu errado", detail: message) {
                Button("Tentar de novo") { Task { await store.load(model) } }
                    .buttonStyle(.brand(.text))
                    .frame(maxWidth: 320)
            }
        case .ready, .listening:
            if !store.lines.isEmpty || !store.partial.isEmpty {
                transcript
            } else if isListening {
                MessageView(
                    title: "Pode falar",
                    detail: "Deixe o iPhone perto de quem fala. O texto aparece aqui.",
                    isLit: true
                )
            } else {
                MessageView(
                    title: "Pronto para ouvir",
                    detail: "Toque em Ouvir. O topo da tela fica rosa enquanto o microfone está ligado."
                )
            }
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: fontSize * 0.7) {
                    ForEach(store.lines) { line in
                        LineView(
                            line: line, fontSize: fontSize,
                            isLatest: line.id == store.lines.last?.id && pendingText == nil
                        )
                    }
                    if let pendingText {
                        Text(pendingText)
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundStyle(Brand.mix)
                            .marked(by: LinearGradient(
                                colors: [Brand.sound, Brand.text], startPoint: .top, endPoint: .bottom
                            ))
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
            .onChange(of: pendingText) { if followsText { proxy.scrollTo("fim", anchor: .bottom) } }
            .overlay(alignment: .bottom) {
                if !followsText {
                    Button {
                        followsText = true
                        proxy.scrollTo("fim", anchor: .bottom)
                    } label: {
                        Label("Ir para o final", systemImage: "arrow.down")
                    }
                    .buttonStyle(.brand(.text))
                    .fixedSize()
                    .padding(.bottom, 8)
                }
            }
        }
    }

    /// O que já dá para mostrar antes de a fala ficar pronta.
    private var pendingText: String? {
        if !store.partial.isEmpty { return store.partial + "…" }
        if isListening, store.isHearingVoice { return "Ouvindo…" }
        if store.isWriting { return "Escrevendo…" }
        return nil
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
            }
            // Rosa cheio chama para ligar; ligado, quem fica rosa é o topo.
            .buttonStyle(.brand(isListening ? .quiet : .sound))
            .disabled(!isListening && store.phase != .ready)

            Button { showsReply = true } label: {
                Label("Escrever", systemImage: "keyboard")
            }
            .buttonStyle(.brand(.text))
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
}

/// Uma fala pronta. A mais recente tem a marca azul e fica mais forte.
private struct LineView: View {
    let line: TranscriptLine
    let fontSize: Double
    let isLatest: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(line.text)
                .font(.system(size: fontSize, weight: .medium))
                .foregroundStyle(isLatest ? Color.primary : Brand.olderText)
                .textSelection(.enabled)
            if line.isUncertain {
                Label("Pode ter erro", systemImage: "questionmark.circle.fill")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(Brand.secondaryText)
            }
        }
        .marked(by: isLatest ? Brand.text : Color.clear)
        .accessibilityElement(children: .combine)
    }
}

private extension View {
    func marked(by style: some ShapeStyle) -> some View {
        padding(.leading, 18)
            .overlay(alignment: .leading) { Capsule().fill(style).frame(width: 6) }
    }
}

/// Mensagem no centro da tela, com o símbolo do app.
private struct MessageView<Extra: View>: View {
    let title: String
    let detail: String
    var isLit = false
    @ViewBuilder var extra: Extra

    var body: some View {
        // Com letra grande ou iPhone deitado, tira o símbolo e depois rola.
        ViewThatFits(in: .vertical) {
            VStack(spacing: 28) {
                LiveLogo(isLit: isLit).frame(width: 210)
                words
            }
            .padding(28)
            words.padding(20)
            ScrollView { words.padding(20) }
        }
    }

    private var words: some View {
        VStack(spacing: 14) {
            Text(title).font(.title.bold()).fontDesign(.rounded)
            Text(detail).font(.title3).foregroundStyle(Brand.secondaryText)
            extra
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: 480)
    }
}

extension MessageView where Extra == EmptyView {
    init(title: String, detail: String, isLit: Bool = false) {
        self.init(title: title, detail: detail, isLit: isLit) { EmptyView() }
    }
}

/// O símbolo aceso mexe com o volume real do microfone.
private struct LiveLogo: View {
    @Environment(TranscriptionStore.self) private var store
    let isLit: Bool

    var body: some View {
        LogoMark(isLit: isLit, level: isLit ? store.level : 1)
    }
}
