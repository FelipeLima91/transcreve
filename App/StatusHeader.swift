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

/// Topo da tela: diz em palavras o que o iPhone está fazendo. A cor e o
/// movimento ficam por conta da `StatusGlow`, atrás dele.
struct StatusHeader<Actions: View>: View {
    let status: ListeningStatus
    @ViewBuilder var actions: Actions

    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var isActive: Bool { status.tone != .off }
    private var isCompact: Bool { verticalSizeClass == .compact }

    var body: some View {
        HStack(spacing: 12) {
            HStack(spacing: 12) {
                // Desligado não há luz, então o símbolo ajuda a notar.
                if !isActive {
                    Image(systemName: status.symbol)
                        .font(.title3.bold())
                        .foregroundStyle(Brand.secondaryText)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.title)
                        .font(.title2.bold())
                        .fontDesign(.rounded)
                    if !isCompact {
                        Text(status.detail)
                            .font(.subheadline)
                            .foregroundStyle(isActive ? Color.primary : Brand.secondaryText)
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
                .padding(.horizontal, 4)
                .background(Color.primary.opacity(0.11), in: Capsule())
                .overlay { Capsule().strokeBorder(Color.primary.opacity(0.18), lineWidth: 1) }
        }
        // Letra maior que isso cortaria o estado, que precisa caber inteiro.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
        .padding(.leading, 20)
        .padding(.trailing, 12)
        .padding(.vertical, isCompact ? 4 : 12)
    }
}

/// Botão de símbolo para o topo da tela.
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
