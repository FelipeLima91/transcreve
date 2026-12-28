import SwiftUI

struct SettingsView: View {
    @Environment(TranscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var modelID: String
    @Binding var fontSize: Double
    @Binding var highContrast: Bool
    @Binding var vibrates: Bool

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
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
                        Text("Vibra quando a fala recomeça após 5 segundos de silêncio.")
                    }
                    .listRowBackground(Brand.surface)
                    Section {
                        LabeledContent("Texto ao vivo", value: store.isInstant ? "Imediato" : "Mais lento")
                    } footer: {
                        Text(store.isInstant
                            ? "As palavras aparecem na hora e são corrigidas logo depois. Tudo no próprio iPhone."
                            : "Para as palavras aparecerem na hora, ative o Ditado em português em Ajustes > Geral > Teclado e libere o Reconhecimento de Fala para o Transcreve.")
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
                    speedSection
                }
                #if DEBUG
                .task {
                    guard TranscriptionStore.demo == "velocidade" else { return }
                    try? await Task.sleep(for: .milliseconds(500))
                    proxy.scrollTo("velocidade", anchor: .bottom)
                }
                #endif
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

    // MARK: Velocidade

    private var speedSection: some View {
        Section {
            LabeledContent("Primeiras palavras", value: seconds(store.speed.firstWords))
            LabeledContent("Texto final", value: seconds(store.speed.finalText))
            LabeledContent("Tempo do modelo", value: seconds(store.speed.model))
            LabeledContent("iPhone", value: store.load.message?.title ?? "Normal")
            Button("Zerar medidas") { store.resetSpeed() }
                .disabled(store.speed.isEmpty)
                .id("velocidade")
        } header: {
            Text("Velocidade")
        } footer: {
            Text("Tempo típico das últimas \(SpeedMeter.Series.limit) falas. As primeiras palavras contam do começo da voz. O texto final conta de quando a pessoa para de falar. Trocar de modelo zera as medidas.")
        }
        .listRowBackground(Brand.surface)
    }

    private func seconds(_ series: SpeedMeter.Series) -> String {
        guard let typical = series.typical else { return "Sem medida" }
        return typical.formatted(.number.precision(.fractionLength(1)).locale(Locale(identifier: "pt_BR"))) + " s"
    }
}
