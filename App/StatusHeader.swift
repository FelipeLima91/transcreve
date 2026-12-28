import SwiftUI

/// O que o iPhone está fazendo agora, em palavras, símbolo e cor.
/// Nunca só pela cor, para funcionar também para quem não distingue cores.
struct ListeningStatus: Equatable {
    enum Tone { case off, listening, speaking }

    var tone: Tone
    var symbol: String
    var title: String
    var detail: String
}

extension TranscriptionStore {
    var status: ListeningStatus {
        switch phase {
        case .downloading, .preparing:
            ListeningStatus(tone: .off, symbol: "hourglass", title: "Preparando", detail: "Ainda não está ouvindo")
        case .failed:
            ListeningStatus(
                tone: .off, symbol: "exclamationmark.triangle.fill",
                title: "Não está ouvindo", detail: "O modelo de voz não abriu"
            )
        case .ready:
            if needsMicrophonePermission {
                ListeningStatus(
                    tone: .off, symbol: "mic.slash.fill",
                    title: "Não está ouvindo", detail: "Falta liberar o microfone"
                )
            } else if isMuted {
                ListeningStatus(
                    tone: .off, symbol: "mic.slash.fill", title: "Microfone desligado",
                    detail: isWriting ? "Terminando de escrever…" : "Toque em Ligar para ouvir"
                )
            } else {
                ListeningStatus(
                    tone: .off, symbol: "hourglass",
                    title: "Não está ouvindo", detail: "Ligando o microfone…"
                )
            }
        case .listening:
            ListeningStatus(tone: .listening, symbol: "mic.fill", title: "Ouvindo", detail: listeningDetail)
        }
    }

    private var listeningDetail: String {
        if isHearingVoice { return "Voz detectada" }
        if isWriting { return "Escrevendo…" }
        if isQuiet { return "Sem voz. Aproxime o iPhone" }
        return "Pode falar"
    }
}

/// Faixa no topo de todas as telas de uso. Fica toda rosa quando o
/// microfone está ligado, para dar para ver de longe.
struct StatusHeader<Actions: View>: View {
    let status: ListeningStatus
    @ViewBuilder var actions: Actions

    @Environment(\.verticalSizeClass) private var verticalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isActive: Bool { status.tone != .off }
    private var isCompact: Bool { verticalSizeClass == .compact }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                indicator
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.title)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                    if !isCompact {
                        Text(status.detail)
                            .font(.subheadline)
                            .foregroundStyle(isActive ? Color.white : Brand.secondaryText)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(status.title). \(status.detail)")
            .accessibilityAddTraits(.updatesFrequently)

            Spacer(minLength: 0)
            HStack(spacing: 0) { actions }
        }
        // Letra maior que isso cortaria o estado, que precisa caber inteiro.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .foregroundStyle(isActive ? Color.white : Color.primary)
        .padding(.leading)
        .padding(.trailing, 8)
        .padding(.vertical, isCompact ? 4 : 12)
        .background { backdrop.ignoresSafeArea(edges: [.top, .horizontal]) }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: status.tone)
    }

    private var indicator: some View {
        ZStack {
            Circle().fill(isActive ? Color.white.opacity(0.22) : Brand.outline.opacity(0.5))
            switch status.tone {
            case .listening:
                VoiceMeter()
            case .speaking:
                Image(systemName: status.symbol)
                    .font(.title3.bold())
                    .symbolEffect(.variableColor.iterative, isActive: !reduceMotion)
            case .off:
                Image(systemName: status.symbol).font(.title3.bold())
            }
        }
        .frame(width: isCompact ? 40 : 52, height: isCompact ? 40 : 52)
    }

    private var backdrop: some View {
        LinearGradient(colors: backdropColors, startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    private var backdropColors: [Color] {
        switch status.tone {
        case .off: [Brand.surface, Brand.surface]
        case .listening: [Brand.sound, Brand.soundDeep]
        case .speaking: [Brand.text, Brand.textDeep]
        }
    }
}

/// Barras que seguem o volume real do microfone. Se elas mexem quando
/// alguém fala, o iPhone está mesmo captando o som.
struct VoiceMeter: View {
    @Environment(TranscriptionStore.self) private var store
    private let shape = [0.55, 1, 0.75, 0.5]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(shape.indices, id: \.self) { index in
                Capsule().frame(width: 5, height: max(5, 32 * store.level * shape[index]))
            }
        }
        .animation(.easeOut(duration: 0.12), value: store.level)
        .accessibilityHidden(true)
    }
}

/// Botão de símbolo para a faixa do topo.
struct HeaderButton: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.title3.weight(.semibold))
                .frame(width: 46, height: 46)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}
