import SwiftUI

extension PhoneLoad {
    /// Símbolo, título e explicação do aviso. Vazio quando está tudo bem.
    var message: (symbol: String, title: String, detail: String)? {
        switch self {
        case .normal: nil
        case .behind: ("tortoise.fill", "iPhone sobrecarregado", "O texto está atrasado")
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
                HStack(spacing: 10) {
                    Image(systemName: message.symbol).font(.title3.bold())
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 8) { words(message.title, message.detail) }
                        VStack(alignment: .leading, spacing: 0) { words(message.title, message.detail) }
                    }
                }
                .foregroundStyle(.black)
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
                .frame(minHeight: 44)
                .background(Color(red: 1, green: 0.84, blue: 0.25), in: RoundedRectangle(cornerRadius: 22))
            }
            .buttonStyle(.plain)
            .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal)
            .padding(.bottom, 6)
            .accessibilityLabel("\(message.title). \(message.detail)")
            .accessibilityHint("Abre os Ajustes")
        }
    }

    @ViewBuilder
    private func words(_ title: String, _ detail: String) -> some View {
        Text(title).font(.body.bold())
        Text(detail).font(.subheadline)
    }
}
