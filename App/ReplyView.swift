import SwiftUI

/// Escreve a resposta em letra grande e lê em voz alta. O microfone fica
/// ligado enquanto a pessoa digita e só desliga durante a leitura.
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
    /// Quantas leituras chegaram ao fim; vibra a cada uma.
    @State private var finishedCount = 0
    @State private var justFinished = false
    /// Texto apagado por último, para poder desfazer.
    @State private var cleared: String?

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var canTurnOnMicrophone: Bool { store.phase == .ready && !player.isSpeaking }

    /// Deixa claro quem está usando o som: o microfone ou o alto-falante.
    private var status: ListeningStatus {
        if player.isSpeaking {
            return ListeningStatus(
                tone: .speaking, symbol: "speaker.wave.3.fill", title: "iPhone falando",
                detail: resumesListening ? "Depois volta a ouvir sozinho" : "Microfone desligado"
            )
        }
        var status = store.status
        if canTurnOnMicrophone { status.detail = "Toque no microfone para ligar" }
        return status
    }

    var body: some View {
        VStack(spacing: 0) {
            StatusHeader(status: status) {
                if canTurnOnMicrophone {
                    HeaderButton(symbol: "mic.fill", label: "Ligar microfone") { listen() }
                }
                HeaderButton(symbol: "xmark", label: "Fechar") { dismiss() }
            }
            if let heard { heardStrip(heard) }
            editor
            bottomBar
        }
        .background(Brand.background.ignoresSafeArea())
        .onAppear {
            isTyping = true
            listen()
            #if DEBUG
            if let demo = TranscriptionStore.demo { showDemo(demo) }
            #endif
        }
        // Se o modelo ainda estava abrindo, liga assim que ficar pronto.
        .onChange(of: store.phase) { old, new in
            if old == .preparing, new == .ready { listen() }
        }
        .onDisappear { player.stop() }
        .sensoryFeedback(.success, trigger: finishedCount)
        .task(id: finishedCount) {
            guard finishedCount > 0 else { return }
            justFinished = true
            try? await Task.sleep(for: .seconds(3))
            if !Task.isCancelled { justFinished = false }
        }
        .onChange(of: text) { justFinished = false }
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

    // MARK: O que a outra pessoa está dizendo

    private var heard: String? {
        store.partial.isEmpty ? store.lines.last?.text : store.partial + "…"
    }

    private func heardStrip(_ heard: String) -> some View {
        Text(heard)
            .font(.title3.weight(.medium))
            .foregroundStyle(store.partial.isEmpty ? Brand.olderText : Brand.mix)
            .lineLimit(2)
            .truncationMode(.head) // o fim da frase é o que acabou de ser dito
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(Brand.surface)
            .accessibilityLabel("Última fala: \(heard)")
    }

    // MARK: Texto

    private var editor: some View {
        GeometryReader { area in
            if player.isSpeaking {
                spokenText(size: fontSize(in: area.size))
            } else {
                typedText(size: fontSize(in: area.size))
            }
        }
        .padding(.horizontal, 12)
        .padding(.top, 4)
    }

    private func typedText(size: CGFloat) -> some View {
        TextEditor(text: $text)
            .font(.system(size: size, weight: .bold))
            .scrollContentBackground(.hidden)
            .focused($isTyping)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Escreva aqui")
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(Brand.secondaryText)
                        .padding(.leading, 5)
                        .padding(.top, 8)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }

    /// Acompanha a voz: a palavra dita agora fica com fundo azul, o que já
    /// foi dito fica forte e o que falta fica apagado.
    private func spokenText(size: CGFloat) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                Text(markedText)
                    .font(.system(size: size, weight: .bold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Mesmas margens do campo de texto, para nada pular.
                    .padding(.horizontal, 5)
                    .padding(.vertical, 8)
                    .id("texto")
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: player.spokenWord) { _, word in
                guard let word else { return }
                let progress = Double(word.location) / Double(max(text.utf16.count, 1))
                withAnimation { proxy.scrollTo("texto", anchor: UnitPoint(x: 0, y: progress)) }
            }
        }
        .contentShape(Rectangle())
        // Tocar no texto para a leitura e volta a escrever.
        .onTapGesture {
            player.stop()
            isTyping = true
        }
    }

    private var markedText: AttributedString {
        guard let spoken = player.spokenWord, let word = Range(spoken, in: text) else {
            return AttributedString(text)
        }
        var now = AttributedString(text[word])
        now.foregroundColor = .white
        now.backgroundColor = Brand.text
        var next = AttributedString(text[word.upperBound...])
        next.foregroundColor = Brand.secondaryText
        return AttributedString(text[..<word.lowerBound]) + now + next
    }

    /// A maior letra em que o texto cabe inteiro, sem partir palavras.
    /// Com o teclado fechado sobra espaço, então ela cresce sozinha.
    private func fontSize(in area: CGSize) -> CGFloat {
        let sizes: [CGFloat] = isTyping || text.isEmpty ? [44, 36, 30] : [84, 68, 54, 44, 36, 30]
        let width = area.width - 12
        let height = area.height - 20
        let words = text.split(whereSeparator: \.isWhitespace).map(String.init)
        return sizes.first { size in
            let font: [NSAttributedString.Key: Any] = [.font: UIFont.systemFont(ofSize: size, weight: .bold)]
            guard words.allSatisfy({ ($0 as NSString).size(withAttributes: font).width <= width }) else { return false }
            let box = (text as NSString).boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: font, context: nil
            )
            return box.height <= height
        } ?? 30
    }

    // MARK: Rodapé

    private var bottomBar: some View {
        VStack(spacing: 8) {
            HStack {
                if isTyping {
                    smallButton("Fechar teclado", symbol: "keyboard.chevron.compact.down") { isTyping = false }
                }
                Spacer(minLength: 8)
                if !text.isEmpty, !player.isSpeaking {
                    smallButton("Limpar", symbol: "xmark.circle.fill") {
                        cleared = text
                        text = ""
                        isTyping = true
                    }
                } else if text.isEmpty, let cleared {
                    smallButton("Desfazer", symbol: "arrow.uturn.backward") { text = cleared }
                }
            }
            Button {
                if player.isSpeaking { player.stop() } else { speak() }
            } label: {
                if player.isSpeaking {
                    Label("Parar", systemImage: "stop.fill")
                } else if justFinished {
                    Label("Terminou de falar", systemImage: "checkmark.circle.fill")
                } else {
                    Label("Falar", systemImage: "speaker.wave.2.fill")
                }
            }
            .buttonStyle(.brand(player.isSpeaking ? .quiet : .text))
            .disabled(isBlank && !player.isSpeaking)
        }
        .padding(.horizontal)
        .padding(.vertical, 10)
    }

    private func smallButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .dynamicTypeSize(...DynamicTypeSize.xxLarge)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(Brand.surface, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: Som

    private func listen() {
        Task { await store.start(vibrates: vibrates) }
    }

    /// Desliga o microfone enquanto fala, para a voz do iPhone não virar
    /// transcrição, e fecha o teclado para o texto aparecer bem grande.
    private func speak() {
        isTyping = false
        justFinished = false
        resumesListening = store.phase == .listening
        store.pause()
        do {
            try player.speak(text) { finished in
                if finished { finishedCount += 1 }
                resumeListening()
            }
        } catch {
            speechFailed = true
            resumeListening()
        }
    }

    private func resumeListening() {
        guard resumesListening else { return }
        resumesListening = false
        listen()
    }

    #if DEBUG
    private func showDemo(_ name: String) {
        if name == "responder-vazio" { return }
        text = "Quero sim! Pode me buscar às uma e meia?"
        if name == "responder-fechado" { isTyping = false }
        if name == "responder-falando" { speak() }
        if name == "responder-marcado" || name == "responder-terminou" { isTyping = false }
        if name == "responder-marcado" { player.showDemo(word: (text as NSString).range(of: "buscar")) }
        if name == "responder-terminou" { finishedCount = 1 }
    }
    #endif
}
