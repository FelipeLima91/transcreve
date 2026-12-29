import SwiftUI

/// Dá a mesma nota ao Transcreve e a outro app, como o do Google, a partir do
/// que foi dito de verdade.
struct CompareTextView: View {
    @Environment(TranscriptionStore.self) private var store
    @State private var expected = QualityTest.phrases.joined(separator: " ")
    @State private var other = ""

    private var ours: String { store.lines.map(\.text).joined(separator: " ") }

    var body: some View {
        Form {
            field("O que foi dito", text: $expected, help: "Já vem com as frases de Scripts/falar.sh. Para um vídeo, cole aqui um texto conferido por alguém. Legenda automática também erra.")
            field("Texto do outro app", text: $other, help: "Toque o mesmo som para os dois, na mesma distância, e cole o texto dele.")
            Section {
                score("Transcreve, conversa atual", text: ours)
                score("Outro app", text: other)
            } header: {
                Text("Palavras certas")
            } footer: {
                Text("Antes de começar, apague a conversa do Transcreve. Nada daqui é salvo nem enviado.")
            }
            .listRowBackground(Brand.surface)
        }
        .settingsPage("Comparar com outro app")
    }

    private func field(_ title: String, text: Binding<String>, help: String) -> some View {
        Section {
            TextField(title, text: text, axis: .vertical).lineLimit(2...6)
            if !text.wrappedValue.isEmpty {
                Button("Limpar", role: .destructive) { text.wrappedValue = "" }
            }
        } header: {
            Text(title)
        } footer: {
            Text(help)
        }
        .listRowBackground(Brand.surface)
    }

    private func score(_ title: String, text: String) -> some View {
        LabeledContent(title, value: text.isEmpty || expected.isEmpty
            ? "Sem texto" : "\(Int(QualityScore.accuracy(expected: expected, got: text).rounded()))%")
    }
}
