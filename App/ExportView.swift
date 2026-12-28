import SwiftUI
import UniformTypeIdentifiers

/// Escolhe falas para copiar, salvar em arquivo ou compartilhar.
struct ExportView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var selected: Set<UUID> = []
    @State private var showsSaver = false
    @State private var message: String?
    @State private var copyCount = 0
    @State private var confirmsClear = false

    private var chosen: [TranscriptLine] { store.lines.filter { selected.contains($0.id) } }
    private var text: String { chosen.map(\.text).joined(separator: "\n") }
    private var copyTitle: String {
        if allSelected || chosen.isEmpty { return "Copiar tudo" }
        return chosen.count == 1 ? "Copiar 1 fala" : "Copiar \(chosen.count) falas"
    }
    private var allSelected: Bool { chosen.count == store.lines.count }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(store.lines) { row($0) }
                } footer: {
                    Text("Cada fala é apagada do app depois de 48 horas. O que você copiar ou salvar continua com você.")
                }
                .listRowBackground(Brand.surface)
                Section {
                    Button(role: .destructive) { confirmsClear = true } label: {
                        Label {
                            Text("Apagar toda a conversa")
                        } icon: {
                            Image(systemName: "trash").foregroundStyle(.red)
                        }
                    }
                }
                .listRowBackground(Brand.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Brand.background)
            .confirmationDialog("Apagar toda a conversa?", isPresented: $confirmsClear, titleVisibility: .visible) {
                Button("Apagar", role: .destructive) {
                    store.clear()
                    dismiss()
                }
            }
            .safeAreaInset(edge: .bottom) { actions }
            .navigationTitle("Conversa")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Fechar", systemImage: "xmark") { dismiss() }
                        .labelStyle(.iconOnly)
                }
                ToolbarItem(placement: .primaryAction) {
                    Button(allSelected ? "Desmarcar" : "Marcar todas") {
                        selected = allSelected ? [] : Set(store.lines.map(\.id))
                    }
                    .disabled(store.lines.isEmpty)
                }
            }
        }
        .onAppear { selected = Set(store.lines.map(\.id)) }
        .onChange(of: selected) { message = nil }
        .sensoryFeedback(.success, trigger: copyCount)
        .fileExporter(
            isPresented: $showsSaver,
            document: TextFile(text: text),
            contentType: .plainText,
            defaultFilename: "Conversa \(Date().formatted(.iso8601.year().month().day()))"
        ) { result in
            switch result {
            case .success: message = "Arquivo salvo"
            case .failure: message = "Não foi possível salvar o arquivo"
            }
        }
    }

    private func row(_ line: TranscriptLine) -> some View {
        let isSelected = selected.contains(line.id)
        return Button {
            if isSelected { selected.remove(line.id) } else { selected.insert(line.id) }
        } label: {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(isSelected ? Color.accentColor : Brand.secondaryText)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(line.text)
                        .font(.title3)
                        .foregroundStyle(Color.primary)
                    Text(line.date, format: .dateTime.day().month().hour().minute())
                        .font(.subheadline)
                        .foregroundStyle(Brand.secondaryText)
                }
                .multilineTextAlignment(.leading)
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var actions: some View {
        VStack(spacing: 8) {
            if let message {
                Label(message, systemImage: "info.circle.fill").font(.headline)
            }
            Button {
                UIPasteboard.general.string = text
                message = "Texto copiado"
                copyCount += 1
            } label: {
                Label(copyTitle, systemImage: "doc.on.doc")
            }
            .buttonStyle(.brand(.text))
            HStack(spacing: 8) {
                Button { showsSaver = true } label: {
                    Label("Salvar", systemImage: "folder")
                }
                ShareLink(item: text) {
                    Label("Enviar", systemImage: "square.and.arrow.up")
                }
            }
            .buttonStyle(.brand(.quiet))
        }
        .disabled(chosen.isEmpty)
        .padding()
        .background(Brand.background)
    }
}

private struct TextFile: FileDocument {
    static let readableContentTypes: [UTType] = [.plainText]
    let text: String

    init(text: String) { self.text = text }

    init(configuration: ReadConfiguration) throws {
        text = String(decoding: configuration.file.regularFileContents ?? Data(), as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}
