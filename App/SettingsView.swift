import SwiftUI

struct SettingsView: View {
    /// O nome é o mesmo da tela de exemplo usada nas fotos.
    private enum Page: String, Hashable { case palavras, correcoes, privacidade, licencas, teste, comparar }

    @Environment(TranscriptionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Binding var modelID: String
    @Binding var fontSize: Double
    @Binding var highContrast: Bool
    @Binding var vibrates: Bool
    @Binding var ignoresNoise: Bool
    @State private var path: [Page] = []

    var body: some View {
        NavigationStack(path: $path) {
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
                        Toggle("Ignorar barulho", isOn: $ignoresNoise)
                    } footer: {
                        Text("Não escreve sons que claramente não são voz. Vozes da TV ainda aparecem. Desligue se alguma fala sumir.")
                    }
                    .listRowBackground(Brand.surface)
                    Section {
                        NavigationLink(value: Page.palavras) {
                            LabeledContent("Minhas palavras", value: store.vocabulary.words.count.formatted())
                        }
                        NavigationLink(value: Page.correcoes) {
                            LabeledContent("Correções automáticas", value: store.vocabulary.corrections.count.formatted())
                        }
                    } header: {
                        Text("Vocabulário")
                    } footer: {
                        Text("Para nomes e palavras que o app costuma errar.")
                    }
                    .listRowBackground(Brand.surface)
                    Section {
                        LabeledContent("Texto ao vivo", value: store.isInstant ? "Imediato" : "Mais lento")
                    } footer: {
                        Text(store.isInstant
                            ? (SpeechModel(rawValue: modelID)?.isApple == true
                                ? "As palavras aparecem na hora, sem a correção do Whisper. Tudo no próprio iPhone."
                                : "As palavras aparecem na hora e são corrigidas logo depois. Tudo no próprio iPhone.")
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
                        Text("Os do Whisper corrigem o texto e gastam mais. Os da Apple devem esquentar menos. O novo ainda está em teste e só abre se tiver português neste iPhone. Todos funcionam no próprio iPhone.")
                    }
                    .listRowBackground(Brand.surface)
                    speedSection
                    Section("Sobre") {
                        NavigationLink("Privacidade", value: Page.privacidade)
                        NavigationLink("Licenças", value: Page.licencas)
                    }
                    .listRowBackground(Brand.surface)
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
            .settingsPage("Ajustes")
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .palavras: WordsView()
                case .correcoes: CorrectionsView()
                case .privacidade: DocumentView(title: "Privacidade", file: "Privacidade")
                case .teste: QualityTestView(currentModel: SpeechModel(rawValue: modelID) ?? .recommended)
                case .comparar: CompareTextView()
                case .licencas: DocumentView(title: "Licenças", file: "Licencas")
                }
            }
            #if DEBUG
            .onAppear {
                if path.isEmpty, let page = TranscriptionStore.demo.flatMap(Page.init) { path = [page] }
            }
            #endif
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
            NavigationLink("Teste automático", value: Page.teste)
            NavigationLink("Comparar com outro app", value: Page.comparar)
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
