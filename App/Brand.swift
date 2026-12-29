import SwiftUI

/// Cores do ícone: rosa é som, azul é texto e lilás é o som virando texto.
enum Brand {
    static let background = color(light: 0xFFFFFF, dark: 0x0B0618)
    static let surface = color(light: 0xF1EEF8, dark: 0x1D1430)
    static let secondaryText = color(light: 0x5A5270, dark: 0xB9B0CC)
    /// Falas anteriores, um pouco atrás da mais recente.
    static let olderText = color(light: 0x3B3450, dark: 0xD5CFE3)

    /// Fundos para texto branco: contraste acima de 4,5 em todos.
    static let sound = color(light: 0xD6125F, dark: 0xD6125F)
    static let text = color(light: 0x1D5FE8, dark: 0x1D5FE8)

    /// Símbolos de aviso: laranja e vermelho do iOS, nas versões de alto contraste.
    static let warning = color(light: 0xC93400, dark: 0xFF9F0A)
    static let critical = color(light: 0xD70015, dark: 0xFF6961)

    /// Texto que ainda está sendo escrito.
    static let mix = color(light: 0x8A1FA8, dark: 0xF3B8FF)

    static func color(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? rgb(dark) : rgb(light) })
    }

    private static func rgb(_ hex: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }
}

extension View {
    /// Vidro nativo do iOS 26. Nos anteriores, o material translúcido do
    /// sistema. Nunca contorno: a forma vem do fundo.
    @ViewBuilder
    func glass(in shape: some Shape, isInteractive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26, *) {
            glassEffect(.regular.interactive(isInteractive), in: shape)
        } else {
            materialBackground(in: shape)
        }
        #else
        materialBackground(in: shape)
        #endif
    }

    private func materialBackground(in shape: some Shape) -> some View {
        background(Color.primary.opacity(0.08), in: shape).background(.regularMaterial, in: shape)
    }
}

/// Botão grande, fácil de achar e de acertar com o dedo.
struct BrandButtonStyle: ButtonStyle {
    enum Kind { case sound, text, quiet }

    let kind: Kind
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.title3.weight(.semibold))
            .fontDesign(.rounded)
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .lineLimit(1)
            .minimumScaleFactor(0.6)
            .foregroundStyle(isEnabled ? foreground : Brand.secondaryText)
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: verticalSizeClass == .compact ? 46 : 60)
            .background(isEnabled ? fill : Color.primary.opacity(0.08), in: Capsule())
            .contentShape(Capsule())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }

    private var foreground: Color { kind == .quiet ? .primary : .white }

    private var fill: Color {
        switch kind {
        case .sound: Brand.sound
        case .text: Brand.text
        case .quiet: Color.primary.opacity(0.14)
        }
    }
}

extension ButtonStyle where Self == BrandButtonStyle {
    static func brand(_ kind: BrandButtonStyle.Kind) -> BrandButtonStyle { BrandButtonStyle(kind: kind) }
}

/// O ícone do app, desenhado. Aceso quando ouve, apagado quando não.
struct LogoMark: View {
    var isLit = true

    private static let size = CGSize(width: 888, height: 752)

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width / Self.size.width, size.height / Self.size.height)
            context.scaleBy(x: scale, y: scale)
            context.translateBy(x: -66, y: -166)

            let sound = Self.quote(extraWidth: 115, scale: 0.98, x: 66, y: 166)
            let text = Self.quote(extraWidth: 0, scale: 1.27, x: 446, y: 246)
            context.fill(sound, with: shading(0xFF5C8A, 0xFF1493, off: 0x5A4E73, in: sound))
            context.fill(text, with: shading(0x28C8FF, 0x2A5BFF, off: 0x463B5E, in: text))
            let both = sound.intersection(text)
            context.fill(both, with: shading(0xFFE6FF, 0xF59CFF, off: 0x74678F, in: both))

            let marks = GraphicsContext.Shading.color(isLit ? .white : Color(white: 0.8))
            for (index, height) in [130.0, 270, 190, 120].enumerated() {
                let bar = CGRect(x: 104 + Double(index) * 84, y: 352 - height / 2, width: 52, height: height)
                context.fill(Path(roundedRect: bar, cornerRadius: 26), with: marks)
            }
            for (index, width) in [262.0, 176, 222].enumerated() {
                let line = CGRect(x: 622, y: 342 + Double(index) * 114, width: width, height: 64)
                context.fill(Path(roundedRect: line, cornerRadius: 32), with: marks)
            }
        }
        .aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
        .shadow(color: isLit ? Color(red: 1, green: 0.2, blue: 0.6).opacity(0.45) : .clear, radius: 28)
        .accessibilityHidden(true)
    }

    private func shading(_ start: UInt32, _ end: UInt32, off: UInt32, in path: Path) -> GraphicsContext.Shading {
        guard isLit else { return .color(Brand.color(light: off, dark: off)) }
        let box = path.boundingRect
        return .linearGradient(
            Gradient(colors: [Brand.color(light: start, dark: start), Brand.color(light: end, dark: end)]),
            startPoint: box.origin,
            endPoint: CGPoint(x: box.maxX, y: box.maxY)
        )
    }

    private static func quote(extraWidth d: Double, scale: Double, x: Double, y: Double) -> Path {
        func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x, y: y) }
        var path = Path()
        path.move(to: point(112, 0))
        path.addArc(tangent1End: point(400 + d, 0), tangent2End: point(400 + d, 112), radius: 112)
        path.addLine(to: point(400 + d, 268))
        path.addCurve(to: point(214 + d, 524), control1: point(400 + d, 408), control2: point(332 + d, 490))
        path.addCurve(to: point(180 + d, 462), control1: point(172 + d, 536), control2: point(148 + d, 490))
        path.addCurve(to: point(244 + d, 380), control1: point(220 + d, 428), control2: point(240 + d, 408))
        path.addArc(tangent1End: point(0, 380), tangent2End: point(0, 268), radius: 112)
        path.addArc(tangent1End: point(0, 0), tangent2End: point(112, 0), radius: 112)
        path.closeSubpath()
        return path.applying(CGAffineTransform(a: scale, b: 0, c: 0, d: scale, tx: x, ty: y))
    }
}
