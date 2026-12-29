import SwiftUI

/// Cor do topo que mostra se o iPhone está ouvindo ou falando: rosa ouvindo,
/// azul falando. É parada de propósito: desenhar sem parar esquenta o iPhone.
struct StatusGlow: View {
    let tone: ListeningStatus.Tone
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let strength = colorScheme == .dark ? 0.8 : 0.3
        LinearGradient(
            stops: [(0.0, 1.0), (0.3, 0.62), (0.62, 0.2), (1.0, 0.0)].map { place, amount in
                Gradient.Stop(color: color.opacity(strength * amount), location: place)
            },
            startPoint: .top, endPoint: .bottom
        )
        .opacity(tone == .off ? 0 : 1)
        .animation(.easeInOut(duration: 0.5), value: tone)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var color: Color { tone == .speaking ? Brand.text : Brand.sound }
}

/// Símbolo do topo. Ouvindo, as barras acendem com o volume real do
/// microfone, como prova de que o som está chegando. Usa só símbolos e
/// efeitos do sistema, que quase não gastam.
struct SoundSymbol: View {
    let status: ListeningStatus
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch status.tone {
            case .listening:
                Image(systemName: "waveform", variableValue: store.level)
            case .speaking:
                Image(systemName: status.symbol)
                    .symbolEffect(.variableColor.iterative, options: .repeating, isActive: !reduceMotion)
            case .off:
                Image(systemName: status.symbol).foregroundStyle(Brand.secondaryText)
            }
        }
        .font(.title2.bold())
        .frame(minWidth: 32)
        .accessibilityHidden(true)
    }
}

/// Três pontinhos do sistema acendendo em sequência: ainda vem texto.
struct ThinkingDots: View {
    let size: Double
    /// Escondidos, param de animar para não gastar bateria.
    let isActive: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Image(systemName: "ellipsis")
            .font(.system(size: size, weight: .bold))
            .foregroundStyle(Brand.mix)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: isActive && !reduceMotion)
            .opacity(isActive ? 1 : 0)
            .accessibilityHidden(true)
    }
}
