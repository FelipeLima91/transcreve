import SwiftUI

/// Luz no topo da tela que mostra se o iPhone está ouvindo ou falando.
/// Rosa e com as bolinhas ondulando para dentro quando ouve; azul e para fora
/// quando fala. As bolinhas acendem com o volume real do microfone.
struct StatusGlow: View {
    let tone: ListeningStatus.Tone

    @Environment(TranscriptionStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GlowField(
            listening: tone == .listening ? 1 : 0,
            speaking: tone == .speaking ? 1 : 0,
            level: tone == .speaking ? 0.6 : store.level,
            isMoving: tone != .off && !reduceMotion,
            isDark: colorScheme == .dark
        )
        .animation(.easeOut(duration: 0.25), value: store.level)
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
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !isMoving)) { timeline in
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
        let spacing = 11.0
        let reach = Double(size.height) * 0.6
        let center = Double(size.width) / 2
        var row = 0
        var y = 6.0
        while y < reach {
            var x = row.isMultiple(of: 2) ? 6.0 : 11.5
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
                    let radius = 0.9 + value * (1 + 1.7 * volume)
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

/// Três bolinhas em sequência: o som chegou e o texto está a caminho.
struct ThinkingDots: View {
    let size: Double
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let colors = [RGB(red: 0.44, green: 0.69, blue: 1), RGB(red: 0.69, green: 0.42, blue: 1), RGB(red: 1, green: 0.31, blue: 0.58)]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: reduceMotion)) { timeline in
            let time = timeline.date.timeIntervalSinceReferenceDate
            HStack(spacing: size * 0.22) {
                ForEach(colors.indices, id: \.self) { index in
                    let lift = reduceMotion ? 0.5 : max(0, sin(time * 5.2 - Double(index) * 0.9))
                    Circle()
                        .fill(colors[index].color(0.45 + 0.55 * lift))
                        .frame(width: size * 0.3, height: size * 0.3)
                        .scaleEffect(0.75 + 0.4 * lift)
                        .offset(y: -size * 0.2 * lift)
                }
            }
        }
        .accessibilityHidden(true)
    }
}
