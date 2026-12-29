import SwiftUI

/// Nomes, lugares e siglas que o modelo costuma errar.
struct WordsView: View {
    @Environment(TranscriptionStore.self) private var store
    @State private var newWord = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        Form {
            Section {
                HStack {
                    TextField("Nome, lugar ou sigla", text: $newWord)
                        .focused($isTyping)
                        .submitLabel(.done)
                        .onSubmit(add)
                    AddButton(isEnabled: !newWord.isBlank && store.vocabulary.canAddWord, action: add)
                }
            } footer: {
                Text(store.vocabulary.canAddWord
                    ? "O app usa a lista como dica para acertar essas palavras. Cadastre só as que ele erra: cada uma deixa o texto um pouco mais lento."
                    : "A lista está cheia, com \(Vocabulary.maximumWords) palavras. Apague uma para adicionar outra.")
            }
            .listRowBackground(Brand.surface)
            if !store.vocabulary.words.isEmpty {
                Section("Palavras") {
                    ForEach(store.vocabulary.words, id: \.self) { Text($0) }
                        .onDelete { store.vocabulary.removeWords(at: $0) }
                }
                .listRowBackground(Brand.surface)
            }
        }
        .settingsPage("Minhas palavras")
        .toolbar { if !store.vocabulary.words.isEmpty { EditButton() } }
    }

    private func add() {
        guard !newWord.isBlank, store.vocabulary.canAddWord else { return }
        withAnimation { store.vocabulary.addWord(newWord) }
        newWord = ""
        isTyping = true
    }
}

/// "Quando escrever X, troque por Y".
struct CorrectionsView: View {
    private enum Field { case wrong, right }

    @Environment(TranscriptionStore.self) private var store
    @State private var wrong = ""
    @State private var right = ""
    @FocusState private var field: Field?

    private var canAdd: Bool { !wrong.isBlank && !right.isBlank }

    var body: some View {
        Form {
            Section {
                TextField("Quando escrever", text: $wrong)
                    .focused($field, equals: .wrong)
                    .submitLabel(.next)
                    .onSubmit { field = .right }
                HStack {
                    TextField("Trocar por", text: $right)
                        .focused($field, equals: .right)
                        .submitLabel(.done)
                        .onSubmit(add)
                    AddButton(isEnabled: canAdd, action: add)
                }
            } footer: {
                Text("Troca só palavras inteiras, nas próximas falas. Evite palavras comuns, para não mudar o que a pessoa disse.")
            }
            .listRowBackground(Brand.surface)
            if !store.vocabulary.corrections.isEmpty {
                Section("Correções") {
                    ForEach(store.vocabulary.corrections) { item in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.right)
                            Text("no lugar de “\(item.wrong)”")
                                .font(.subheadline)
                                .foregroundStyle(Brand.secondaryText)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    .onDelete { store.vocabulary.removeCorrections(at: $0) }
                }
                .listRowBackground(Brand.surface)
            }
        }
        .settingsPage("Correções automáticas")
        .toolbar { if !store.vocabulary.corrections.isEmpty { EditButton() } }
    }

    private func add() {
        guard canAdd else { return }
        withAnimation { store.vocabulary.addCorrection(wrong: wrong, right: right) }
        wrong = ""
        right = ""
        field = .wrong
    }
}

private struct AddButton: View {
    let isEnabled: Bool
    let action: () -> Void

    var body: some View {
        Button("Adicionar", systemImage: "plus.circle.fill", action: action)
            .labelStyle(.iconOnly)
            .font(.title2)
            .buttonStyle(.borderless)
            .disabled(!isEnabled)
    }
}

/// Texto longo que vem dentro do app, como licenças e privacidade.
struct DocumentView: View {
    let title: String
    let file: String

    private var paragraphs: [String] {
        guard let url = Bundle.main.url(forResource: file, withExtension: "txt"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return ["Não foi possível abrir este texto."] }
        // As licenças vêm com linhas curtas, que quebrariam no meio da frase.
        return text.components(separatedBy: "\n\n").map { paragraph in
            paragraph.split(separator: "\n")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " ")
        }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 14) {
                ForEach(Array(paragraphs.enumerated()), id: \.offset) { _, paragraph in
                    if paragraph.hasPrefix("# ") {
                        Text(paragraph.dropFirst(2)).font(.headline).padding(.top, 10)
                            .accessibilityAddTraits(.isHeader)
                    } else {
                        Text(paragraph)
                    }
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .settingsPage(title)
    }
}

extension View {
    /// Fundo e título iguais em todas as páginas dos Ajustes.
    func settingsPage(_ title: String) -> some View {
        scrollContentBackground(.hidden)
            .background(Brand.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

private extension String {
    var isBlank: Bool { trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
}
