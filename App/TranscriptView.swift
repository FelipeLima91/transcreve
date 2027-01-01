import SwiftUI

struct TranscriptView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    @AppStorage("modelo") private var modelID = SpeechModel.recommended.rawValue
    @AppStorage("tamanhoLetra") private var fontSize = 32.0
    @AppStorage("altoContraste") private var highContrast = true
    @AppStorage("vibrar") private var vibrates = true
    @AppStorage("ignorarBarulho") private var ignoresNoise = true
    /// Parte da tela dividida que fica com a transcrição.
    @AppStorage("divisao") private var topShare = 0.5

    @State private var showsSettings = false
    @State private var isWriting = false
    @State private var replyText = ""
    @State private var player = VoicePlayer()
    @State private var showsExport = false
    @State private var followsText = true
    @State private var touch = LastTouch()

    private var model: SpeechModel { SpeechModel(rawValue: modelID) ?? .recommended }
    private var isListening: Bool { store.phase == .listening }
    private var isLandscape: Bool { verticalSizeClass == .compact }
    private var split: AnyLayout {
        isLandscape ? AnyLayout(HStackLayout(spacing: 0)) : AnyLayout(VStackLayout(spacing: 0))
    }

    /// Deixa claro quem está usando o som: o microfone ou o alto-falante.
    private var status: ListeningStatus {
        if player.isSpeaking {
            return ListeningStatus(
                tone: .speaking, symbol: "speaker.wave.3.fill", title: "iPhone falando",
                detail: store.needsMicrophonePermission ? "Microfone desligado" : "Depois volta a ouvir sozinho"
            )
        }
        var status = store.status
        if isWriting, store.isMuted, store.phase == .ready { status.detail = "Toque no microfone para ligar" }
        return status
    }

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(status: status) {
                if isListening, !player.isSpeaking {
                    HeaderButton(symbol: "pause.fill", label: "Pausar microfone") { store.mute() }
                } else if isWriting, store.isMuted {
                    HeaderButton(symbol: "mic.fill", label: "Ligar microfone") { store.unmute() }
                }
                if !store.lines.isEmpty {
                    HeaderButton(symbol: "square.and.arrow.up", label: "Salvar, copiar ou apagar conversa") {
                        showsExport = true
                    }
                }
                HeaderButton(symbol: "gearshape.fill", label: "Ajustes") { showsSettings = true }
            }
            LoadBadge(load: store.load) { showsSettings = true }
            if let notice = store.notice { noticeCard(notice) }
            // Escrevendo, a tela se divide: a conversa continua à vista em cima
            // (ou ao lado, com o iPhone deitado) e o texto fica embaixo.
            GeometryReader { area in
                split {
                    content
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .frame(height: isWriting && !isLandscape ? area.size.height * topShare : nil)
                    if isWriting {
                        ReplyView(text: $replyText, player: player) { isWriting = false }
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .overlay(alignment: .top) {
                                if !isLandscape { divider(height: area.size.height) }
                            }
                    }
                }
            }
            .coordinateSpace(.named("divisão"))
            if !isWriting, store.isMuted, store.phase == .ready { bottomBar }
        }
        .background {
            Brand.background
                .overlay(alignment: .top) {
                    StatusGlow(tone: status.tone).frame(height: isLandscape ? 230 : 400)
                }
                .ignoresSafeArea()
        }
        .animation(.easeInOut(duration: 0.3), value: store.load)
        .animation(.easeInOut(duration: 0.3), value: store.notice)
        .preferredColorScheme(highContrast ? .dark : nil)
        // Confirma pelo tato que o microfone ligou ou desligou.
        .sensoryFeedback(trigger: isListening) { _, isOn in isOn ? SensoryFeedback.success : SensoryFeedback.impact(weight: .medium) }
        .task(id: modelID) { await store.load(model) }
        .task {
            await store.requestMicrophone()
            await store.keepListening()
        }
        .onChange(of: ignoresNoise, initial: true) { store.ignoresNoise = ignoresNoise }
        .onChange(of: vibrates, initial: true) { store.vibrates = vibrates }
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                store.removeExpired()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { store.removeExpired() }
            // Volta a ouvir sozinho quando a pessoa retorna ao app, e mantém
            // as falas anteriores ocultas até deslizar para cima.
            if phase == .background {
                store.pause()
                store.hideHistory()
            }
        }
        .sheet(isPresented: $showsSettings) {
            SettingsView(
                modelID: $modelID, fontSize: $fontSize,
                highContrast: $highContrast, vibrates: $vibrates, ignoresNoise: $ignoresNoise
            )
        }
        .sheet(isPresented: $showsExport) { ExportView() }
        #if DEBUG
        .task {
            guard UserDefaults.standard.bool(forKey: "autoteste") else { return }
            await QualityTest().run(QualityTest.Options(models: [model]), store: store)
        }
        .onAppear {
            showsSettings = ["ajustes", "velocidade", "palavras", "correcoes", "privacidade", "licencas", "teste", "comparar"]
                .contains(TranscriptionStore.demo)
            showsExport = TranscriptionStore.demo == "conversa"
            isWriting = TranscriptionStore.demo?.hasPrefix("responder") == true
        }
        #endif
    }

    private func noticeCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(Brand.warning)
                .frame(minWidth: 30)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                Text(text).font(.body)
                if store.needsMicrophonePermission, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Abrir Ajustes") { openURL(url) }
                        .font(.body.weight(.semibold))
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.capsule)
                        .tint(Brand.text)
                }
            }
            .padding(.vertical, 2)
            Spacer(minLength: 0)
            Button { store.notice = nil } label: {
                Image(systemName: "xmark")
                    .font(.footnote.bold())
                    .foregroundStyle(Brand.secondaryText)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(-10)
            .accessibilityLabel("Fechar aviso")
        }
        .bannerStyle()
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
            Group {
                if !store.visibleLines.isEmpty || isWaitingForText {
                    transcript
                } else if isListening {
                    MessageView(
                        title: "Pode falar",
                        detail: "Deixe o iPhone perto de quem fala. Toque na tela para escrever.",
                        isLit: true
                    ) {
                        if store.hasHiddenHistory { historyHint }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { openReply() }
                    .simultaneousGesture(revealHistoryGesture)
                } else {
                    offMessage
                        .contentShape(Rectangle())
                        .onTapGesture { openReply() }
                        .simultaneousGesture(revealHistoryGesture)
                }
            }
            .accessibilityAction(named: "Escrever") { openReply() }
            .accessibilityAction(named: "Mostrar histórico") {
                if store.hasHiddenHistory { revealHistory() }
            }
        }
    }

    @ViewBuilder
    private var offMessage: some View {
        if store.needsMicrophonePermission {
            MessageView(
                title: "Falta liberar o microfone",
                detail: "Sem ele o app não consegue mostrar o que as pessoas falam."
            ) {
                if store.hasHiddenHistory { historyHint }
            }
        } else if store.isMuted {
            MessageView(
                title: "Microfone desligado",
                detail: "Toque em Ligar. O topo da tela fica rosa enquanto o iPhone está ouvindo."
            ) {
                if store.hasHiddenHistory { historyHint }
            }
        } else {
            MessageView(title: "Ligando o microfone", detail: "Já vai começar a ouvir.") {
                if store.hasHiddenHistory { historyHint }
            }
        }
    }

    private var historyHint: some View {
        Label("Deslize para cima para ver o histórico", systemImage: "chevron.up")
            .font(.footnote.weight(.medium))
            .foregroundStyle(Brand.secondaryText)
            .padding(.top, 8)
            .accessibilityHint("Mostra as falas das últimas 48 horas")
    }

    private var revealHistoryGesture: some Gesture {
        DragGesture(minimumDistance: 24).onEnded { drag in
            guard store.hasHiddenHistory,
                  abs(drag.translation.height) > 40,
                  abs(drag.translation.height) > abs(drag.translation.width)
            else { return }
            revealHistory()
        }
    }

    private func openReply() {
        guard !isWriting else { return }
        followsText = true
        isWriting = true
    }

    private func revealHistory() {
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.35)) {
            store.showHistory()
        }
    }

    private var transcript: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: fontSize * 0.7) {
                    if store.hasHiddenHistory {
                        Label("Puxe para ver o histórico", systemImage: "chevron.up")
                            .font(.footnote.weight(.medium))
                            .foregroundStyle(Brand.secondaryText)
                            .frame(maxWidth: .infinity, alignment: .center)
                    }
                    ForEach(store.visibleLines) { line in
                        LineView(
                            line: line, fontSize: fontSize,
                            isLatest: line.id == store.visibleLines.last?.id && store.liveText.isEmpty
                        )
                    }
                    if !store.liveText.isEmpty {
                        Text(store.liveText)
                            .font(.system(size: fontSize, weight: .medium))
                            .foregroundStyle(Brand.mix)
                            .marked(by: LinearGradient(
                                colors: [Brand.sound, Brand.text], startPoint: .top, endPoint: .bottom
                            ))
                            .accessibilityHidden(true) // muda a cada segundo
                    }
                    // Só pontinhos, sem palavra que pareça ter sido dita. O lugar
                    // deles é fixo, para o texto não pular quando somem.
                    ThinkingDots(size: max(fontSize * 0.6, 18), isActive: isWaitingForText)
                        .frame(height: max(fontSize * 0.6, 18))
                        .padding(.leading, 18)
                        .id("fim")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .onGeometryChange(for: Bool.self) { content in
                    // Puxar o topo para baixo revela as falas anteriores (48h).
                    content.frame(in: .scrollView).minY > 50
                } action: { pulledDown in
                    guard pulledDown, store.hasHiddenHistory else { return }
                    revealHistory()
                }
                .onGeometryChange(for: Bool.self) { content in
                    // Longe é ter mais de um terço da tela escondido embaixo.
                    let visible = content.bounds(of: .scrollView)?.height ?? 0
                    return content.frame(in: .scrollView).maxY - visible > max(visible / 3, 120)
                } action: { isFar in
                    if !isFar {
                        followsText = true
                    } else if touch.isRecent(within: 4) { // só se foi a pessoa, não o texto novo
                        followsText = false
                    }
                }
            }
            // O texto some aos poucos embaixo do topo, sem corte seco.
            .mask {
                VStack(spacing: 0) {
                    LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 18)
                    Color.black
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { openReply() }
            // Enquanto a pessoa arrasta, o texto novo não puxa a tela.
            .simultaneousGesture(DragGesture(minimumDistance: 12).onChanged { _ in touch.date = Date() })
            .onAppear { proxy.scrollTo("fim", anchor: .bottom) }
            // A área muda com o teclado e com a tela dividida.
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { _ in
                guard followsText else { return }
                proxy.scrollTo("fim", anchor: .bottom)
                // De novo depois que o teclado termina de subir ou descer,
                // senão a última fala fica cortada.
                Task {
                    try? await Task.sleep(for: .milliseconds(400))
                    if followsText { proxy.scrollTo("fim", anchor: .bottom) }
                }
            }
            .onChange(of: store.visibleLines.last?.id) { scrollToEnd(proxy) }
            .onChange(of: store.liveText) { scrollToEnd(proxy) }
            .overlay(alignment: .bottomTrailing) {
                if !followsText {
                    Button {
                        followsText = true
                        touch.date = .distantPast
                        scrollToEnd(proxy)
                    } label: {
                        Image(systemName: "arrow.down")
                            .font(.title3.weight(.semibold))
                            .frame(width: 48, height: 48)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .glass(in: Circle(), isInteractive: true)
                    .padding(.trailing, 16)
                    .padding(.bottom, 12)
                    .accessibilityLabel("Ir para o final")
                    .transition(.opacity)
                }
            }
            .animation(.easeInOut(duration: 0.2), value: followsText)
        }
    }

    /// Alguém está falando ou a fala ainda está virando texto.
    private var isWaitingForText: Bool {
        !store.liveText.isEmpty || store.isWriting || (isListening && store.isHearingVoice)
    }

    /// Sobe devagar, para o olho não perder a linha.
    private func scrollToEnd(_ proxy: ScrollViewProxy) {
        guard followsText else { return }
        if touch.isRecent(within: 1.5) {
            guard !touch.isWaiting else { return }
            touch.isWaiting = true
            Task {
                try? await Task.sleep(for: .seconds(1.6))
                touch.isWaiting = false
                scrollToEnd(proxy)
            }
            return
        }
        withAnimation(reduceMotion ? nil : .smooth(duration: 0.6)) { proxy.scrollTo("fim", anchor: .bottom) }
    }

    // MARK: Tela dividida

    /// Barrinha entre a transcrição e o texto. Arrastar dá mais espaço a um dos dois.
    private func divider(height: CGFloat) -> some View {
        // A mesma barrinha dos painéis do iOS.
        Capsule()
            .fill(Brand.secondaryText)
            .frame(width: 40, height: 5)
            // Área de toque maior que o desenho.
            .frame(width: 140, height: 44)
            .contentShape(Rectangle())
            .offset(y: -12)
            .gesture(
                DragGesture(minimumDistance: 2, coordinateSpace: .named("divisão")).onChanged { drag in
                    setTopShare(drag.location.y / max(height, 1))
                }
            )
            .accessibilityElement()
            .accessibilityLabel("Divisão da tela")
            .accessibilityValue("Transcrição com \(Int((topShare * 100).rounded())) por cento")
            .accessibilityAdjustableAction { direction in
                setTopShare(topShare + (direction == .increment ? 0.1 : -0.1))
            }
    }

    private func setTopShare(_ share: Double) {
        topShare = min(max(share, 0.25), 0.7)
    }

    // MARK: Rodapé

    private var bottomBar: some View {
        // O microfone liga sozinho. Este botão só aparece se a pessoa pausou.
        Button {
            followsText = true
            store.unmute()
        } label: {
            Label("Ligar", systemImage: "mic.fill")
        }
        .buttonStyle(.brand(.sound))
        .accessibilityLabel("Ligar microfone")
        .padding(.horizontal)
        .padding(.vertical, 10)
    }
}

/// Última vez que a pessoa arrastou a conversa. Não redesenha a tela ao mudar.
@MainActor
private final class LastTouch {
    var date = Date.distantPast
    var isWaiting = false

    func isRecent(within seconds: Double) -> Bool { Date().timeIntervalSince(date) < seconds }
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
                LogoMark(isLit: isLit).frame(width: 210)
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
