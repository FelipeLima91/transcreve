import SwiftUI

/// Metade de baixo da tela: escreve em letra grande e lê em voz alta, com a
/// transcrição andando na metade de cima. O microfone fica ligado enquanto a
/// pessoa digita e só desliga durante a leitura.
struct ReplyView: View {
    /// Fica na tela principal, para o texto não se perder ao fechar.
    @Binding var text: String
    let player: VoicePlayer
    let close: () -> Void

    @Environment(TranscriptionStore.self) private var store
    @Environment(\.scenePhase) private var scenePhase
    @FocusState private var isTyping: Bool
    @State private var speechFailed = false
    /// Quantas leituras chegaram ao fim; vibra a cada uma.
    @State private var finishedCount = 0
    @State private var justFinished = false
    /// Texto apagado por último, para poder desfazer.
    @State private var cleared: String?

    private var isBlank: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            editor
            bottomBar
        }
        .background {
            UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24)
                .fill(Brand.surface)
                .ignoresSafeArea(edges: [.bottom, .horizontal])
        }
        .onAppear {
            isTyping = true
            store.unmute()
            #if DEBUG
            if let demo = TranscriptionStore.demo { showDemo(demo) }
            #endif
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
            if phase == .background { player.stop() }
        }
        .alert("Não foi possível falar o texto", isPresented: $speechFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("O som pode estar em uso por outro app ou ligação. Tente de novo.")
        }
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
        .padding(.top, 18) // espaço da barrinha
    }

    private func typedText(size: CGFloat) -> some View {
        TextEditor(text: $text)
            .font(.system(size: size, weight: .bold))
            .scrollContentBackground(.hidden)
            .focused($isTyping)
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text("Escreva aqui")
                        .font(.system(size: size, weight: .bold))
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

    /// Uma linha só, para sobrar espaço para o texto acima do teclado.
    private var bottomBar: some View {
        HStack(spacing: 8) {
            iconButton("Fechar", symbol: "xmark", action: close)
            if isTyping {
                iconButton("Esconder teclado", symbol: "keyboard.chevron.compact.down") { isTyping = false }
            }
            if !text.isEmpty, !player.isSpeaking {
                iconButton("Limpar texto", symbol: "eraser.fill") {
                    cleared = text
                    text = ""
                    isTyping = true
                }
            } else if text.isEmpty, let cleared {
                iconButton("Desfazer", symbol: "arrow.uturn.backward") { text = cleared }
            }
            Button {
                if player.isSpeaking { player.stop() } else { speak() }
            } label: {
                if player.isSpeaking {
                    Label("Parar", systemImage: "stop.fill")
                } else if justFinished {
                    Label("Terminou", systemImage: "checkmark.circle.fill")
                } else {
                    Label("Falar", systemImage: "speaker.wave.2.fill")
                }
            }
            .buttonStyle(.brand(player.isSpeaking ? .quiet : .text))
            .disabled(isBlank && !player.isSpeaking)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func iconButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .dynamicTypeSize(...DynamicTypeSize.xLarge)
                .frame(width: 48, height: 48)
                .background(Brand.background, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    // MARK: Som

    /// Desliga o microfone enquanto fala, para a voz do iPhone não virar
    /// transcrição, e fecha o teclado para o texto aparecer bem grande.
    private func speak() {
        isTyping = false
        justFinished = false
        store.suspend()
        do {
            try player.speak(text) { finished in
                if finished { finishedCount += 1 }
                store.resume()
            }
        } catch {
            speechFailed = true
            store.resume()
        }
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
