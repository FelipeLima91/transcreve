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
                    Text("Assim fica a conversa")
                        .font(.system(size: fontSize, weight: .medium))
                    Slider(value: $fontSize, in: 20...72, step: 2) {
                        Text("Tamanho da letra")
                    } minimumValueLabel: {
                        Text("A").font(.body)
                    } maximumValueLabel: {
                        Text("A").font(.largeTitle)
                    }
                    .tint(Brand.text)
                    .accessibilityValue("\(Int(fontSize)) pontos")
                    Toggle("Sempre usar fundo escuro", isOn: $highContrast)
                }
                .listRowBackground(Brand.surface)
                Section {
                    Toggle("Vibrar quando alguém falar", isOn: $vibrates)
                } footer: {
                    Text("Vibra quando a fala recomeça após 5 segundos de silêncio. Vale a partir da próxima vez que tocar em Ouvir.")
                }
                .listRowBackground(Brand.surface)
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
                .listRowBackground(Brand.surface)
            }
            .tint(Brand.sound)
            .scrollContentBackground(.hidden)
            .background(Brand.background)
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
