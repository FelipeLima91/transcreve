import SwiftUI

/// Luz no topo da tela que mostra se o iPhone está ouvindo ou falando.
/// Rosa e com as bolinhas ondulando para dentro quando ouve; azul e para fora
/// quando fala. As bolinhas acendem com o volume real do microfone.
/// Desenhar gasta bateria: só se mexe com voz e para se o iPhone esquentar.
struct StatusGlow: View {
    let tone: ListeningStatus.Tone

    @Environment(TranscriptionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    private var isActive: Bool { tone == .speaking || (tone == .listening && store.isHearingVoice) }
    private var isMoving: Bool { isActive && !reduceMotion && !store.load.isHot }

    var body: some View {
        GlowField(
            listening: tone == .listening ? 1 : 0,
            speaking: tone == .speaking ? 1 : 0,
            level: tone == .speaking ? 0.6 : (isMoving ? store.level : 0.2),
            isMoving: isMoving,
            isDark: colorScheme == .dark
        )
        // O volume muda sem animação: ela redesenharia tudo a cada quadro da tela.
        .animation(.easeOut(duration: 0.4), value: isMoving)
        .animation(.easeInOut(duration: 0.8), value: tone)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct GlowField: View, Animatable {
    var listening: Double
    var speaking: Double
    var level: Double
    let isMoving: Bool
    let isDark: Bool

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(listening, speaking), level) }
        set {
            listening = newValue.first.first
            speaking = newValue.first.second
            level = newValue.second
        }
    }

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: !isMoving)) { timeline in
            Canvas { context, size in
                draw(in: &context, size: size, time: timeline.date.timeIntervalSinceReferenceDate)
            }
        }
    }

    private func draw(in context: inout GraphicsContext, size: CGSize, time: Double) {
        let strength = min(1, listening + speaking)
        guard strength > 0.01 else { return }
        let share = speaking / (listening + speaking)
        // O leitor do iPhone não informa o volume, então a luz pulsa sozinha.
        let pulse = share * 0.3 * sin(time * 5.9) * sin(time * 2.4)
        let volume = min(max(level + pulse, 0), 1)

        let color = RGB.sound.mixed(with: .text, share)
        let glow = (isDark ? 0.86 : 0.34) * strength * (0.86 + 0.14 * volume)
        let stops = [(0.0, 1.0), (0.3, 0.62), (0.62, 0.2), (1.0, 0.0)].map { place, amount in
            Gradient.Stop(color: color.color(glow * amount), location: place)
        }
        context.fill(
            Path(CGRect(origin: .zero, size: size)),
            with: .linearGradient(Gradient(stops: stops), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height))
        )

        let bright = isDark ? RGB.lightSound.mixed(with: .lightText, share) : color
        let blend = isDark ? RGB.lightMix : RGB.mix
        let spacing = 15.0
        let reach = Double(size.height) * 0.6
        let center = Double(size.width) / 2
        var row = 0
        var y = 6.0
        while y < reach {
            var x = row.isMultiple(of: 2) ? 6.0 : 13.5
            let fade = 1 - y / reach
            while x < Double(size.width) {
                let distance = hypot(x - center, (y + 30) * 1.25) * 0.045
                let inward = 0.5 + 0.5 * sin(distance + time * 2.6)
                let outward = 0.5 + 0.5 * sin(distance - time * 3.2)
                let wave = inward * (1 - share) + outward * share
                let cloud = 0.5 + 0.5 * sin(x * 0.021 + time * 0.7) * cos(y * 0.03 - time * 0.5)
                let value = wave * cloud * fade
                let alpha = min(0.75, value * (0.6 + 0.65 * volume)) * strength
                if alpha > 0.03 {
                    let radius = 1.1 + value * (1.2 + 2 * volume)
                    let tint = bright.mixed(with: blend, 0.5 + 0.5 * sin(x * 0.012 + time * 0.6))
                    let dot = CGRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2)
                    context.fill(Path(ellipseIn: dot), with: .color(tint.color(alpha)))
                }
                x += spacing
            }
            y += spacing
            row += 1
        }
    }
}

/// Cor em números, para misturar rosa, azul e lilás a cada quadro.
private struct RGB {
    var red: Double
    var green: Double
    var blue: Double

    static let sound = RGB(red: 0.84, green: 0.07, blue: 0.37)
    static let text = RGB(red: 0.11, green: 0.37, blue: 0.91)
    static let mix = RGB(red: 0.54, green: 0.12, blue: 0.66)
    static let lightSound = RGB(red: 1, green: 0.59, blue: 0.77)
    static let lightText = RGB(red: 0.59, green: 0.8, blue: 1)
    static let lightMix = RGB(red: 0.84, green: 0.63, blue: 1)

    func mixed(with other: RGB, _ amount: Double) -> RGB {
        RGB(
            red: red + (other.red - red) * amount,
            green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }

    func color(_ opacity: Double) -> Color {
        Color(red: red, green: green, blue: blue, opacity: opacity)
    }
}

/// Três pontinhos que acendem em sequência, como no iMessage: ainda vem texto.
struct ThinkingDots: View {
    let size: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 15, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: size * 0.18) {
                ForEach(0..<3, id: \.self) { index in
                    let light = reduceMotion ? 1 : 0.5 + 0.5 * sin(time * 5 - Double(index) * 1.1)
                    Circle()
                        .fill(Brand.mix)
                        .frame(width: size * 0.3, height: size * 0.3)
                        .opacity(0.35 + 0.65 * light)
                        .scaleEffect(0.88 + 0.12 * light)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
