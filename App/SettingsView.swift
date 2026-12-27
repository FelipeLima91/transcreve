import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var modelID: String
    @Binding var fontSize: Double
    @Binding var highContrast: Bool
    @Binding var vibrates: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section("Texto") {
                    Slider(value: $fontSize, in: 20...72, step: 2) {
                        Text("Tamanho da letra")
                    } minimumValueLabel: {
                        Text("A").font(.body)
                    } maximumValueLabel: {
                        Text("A").font(.largeTitle)
                    }
                    .accessibilityValue("\(Int(fontSize)) pontos")
                    Text("Exemplo de texto")
                        .font(.system(size: fontSize, weight: .medium))
                    Toggle("Fundo preto", isOn: $highContrast)
                }
                Section {
                    Toggle("Vibrar quando alguém falar", isOn: $vibrates)
                } footer: {
                    Text("Vibra quando a fala recomeça após 5 segundos de silêncio. Vale a partir da próxima vez que tocar em Ouvir.")
                }
                Section {
                    Picker("Modelo", selection: $modelID) {
                        ForEach(SpeechModel.compatible) { Text($0.name).tag($0.rawValue) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("Modelo de voz")
                } footer: {
                    Text("Trocar de modelo pode exigir um novo download. Se o texto demorar ou o iPhone esquentar, escolha um mais leve.")
                }
            }
            .navigationTitle("Ajustes")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Pronto") { dismiss() }
                }
            }
        }
    }
}
