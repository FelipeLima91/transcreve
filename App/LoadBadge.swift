import SwiftUI

extension View {
    /// Cartão de aviso no padrão do iOS: fundo neutro e cor só no símbolo.
    func bannerStyle() -> some View {
        padding(.horizontal, 16)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Brand.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Brand.outline, lineWidth: 1)
            }
            .padding(.horizontal)
            .padding(.bottom, 8)
            .transition(.move(edge: .top).combined(with: .opacity))
    }
}

extension PhoneLoad {
    /// Símbolo, título e explicação do aviso. Vazio quando está tudo bem.
    var message: (symbol: String, title: String, detail: String)? {
        switch self {
        case .normal: nil
        case .behind: ("gauge.with.dots.needle.100percent", "iPhone sobrecarregado", "O texto está atrasado")
        case .hot: ("thermometer.high", "iPhone quente", "O texto pode demorar")
        case .veryHot: ("thermometer.high", "iPhone muito quente", "Feche o app para esfriar")
        }
    }
}

/// Aviso logo abaixo do topo. Aparece só quando algo deixa o texto lento e
/// some sozinho. O toque abre os Ajustes, onde dá para trocar o modelo.
struct LoadBadge: View {
    let load: PhoneLoad
    let action: () -> Void

    var body: some View {
        if let message = load.message {
            Button(action: action) {
                HStack(spacing: 12) {
                    Image(systemName: message.symbol)
                        .font(.title2)
                        .foregroundStyle(load == .veryHot ? Brand.critical : Brand.warning)
                        .frame(minWidth: 30)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(message.title).font(.headline)
                        Text(message.detail).font(.subheadline).foregroundStyle(Brand.secondaryText)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(Brand.secondaryText)
                }
                .bannerStyle()
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .accessibilityLabel("\(message.title). \(message.detail)")
            .accessibilityHint("Abre os Ajustes")
        }
    }
}
