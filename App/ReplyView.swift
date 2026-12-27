import SwiftUI

/// Campo para digitar e mostrar a resposta em letra grande para a outra pessoa.
struct ReplyView: View {
    @Environment(\.dismiss) private var dismiss
    @FocusState private var isTyping: Bool
    @State private var text = ""

    var body: some View {
        NavigationStack {
            TextField("Digite para mostrar", text: $text, axis: .vertical)
                .font(.system(size: 44, weight: .bold))
                .minimumScaleFactor(0.5)
                .focused($isTyping)
                .padding()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .contentShape(Rectangle())
                .onTapGesture { isTyping = true }
                .onAppear { isTyping = true }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Fechar") { dismiss() }
                    }
                    ToolbarItemGroup(placement: .primaryAction) {
                        Button("Limpar") { text = ""; isTyping = true }
                            .disabled(text.isEmpty)
                        Button("Mostrar") { isTyping = false }
                            .disabled(text.isEmpty || !isTyping)
                    }
                }
        }
    }
}
