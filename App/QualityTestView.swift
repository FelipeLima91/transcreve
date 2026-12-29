import SwiftUI

/// Tela do teste automático, dentro dos Ajustes.
struct QualityTestView: View {
    private enum Choice: Hashable { case all, current }

    let currentModel: SpeechModel
    @Environment(TranscriptionStore.self) private var store
    @State private var test = QualityTest()
    @State private var choice = Choice.all
    @State private var minutes = 0.0
    @State private var usesMicrophone = false

    private var models: [SpeechModel] {
        guard choice == .all, !usesMicrophone else { return [currentModel] }
        // O da Apple vai primeiro: deve esquentar menos e atrapalhar menos o outro.
        return (SpeechModel.hasApple ? [.appleNew] : []) + [currentModel == .appleNew ? .recommended : currentModel]
    }

    var body: some View {
        Form {
            if test.isRunning { running } else { options }
            if !test.isRunning, !test.summary.isEmpty { results }
        }
        .settingsPage("Teste automático")
        .navigationBarBackButtonHidden(test.isRunning)
        .interactiveDismissDisabled(test.isRunning)
        .onDisappear { if test.isRunning { test.stop() } }
    }

    @ViewBuilder
    private var options: some View {
        Section {
            Picker("Som", selection: $usesMicrophone) {
                Text("Voz do iPhone").tag(false)
                Text("Microfone").tag(true)
            }
            if !usesMicrophone {
                Picker("Modelo", selection: $choice) {
                    Text("Apple e Whisper").tag(Choice.all)
                    Text("Só o atual").tag(Choice.current)
                }
                Picker("Duração de cada um", selection: $minutes) {
                    Text("1 rodada").tag(0.0)
                    Text("10 minutos").tag(10.0)
                }
            }
        } footer: {
            Text(usesMicrophone
                ? "Usa o modelo atual. Toque em Começar, rode Scripts/falar.sh no Mac com o iPhone por perto e toque em Terminar no fim."
                : "O iPhone gera a voz e entrega direto ao app, sem tocar som. Uma rodada compara os textos. Para medir o calor, use 10 minutos, com o iPhone frio e fora do cabo.")
        }
        .listRowBackground(Brand.surface)
        Section {
            Button("Começar") {
                let options = QualityTest.Options(
                    models: models, source: usesMicrophone ? .microphone : .synthetic,
                    minutes: usesMicrophone ? 0 : minutes
                )
                Task { await test.run(options, store: store) }
            }
        } footer: {
            Text("Deixe o app aberto. Sua conversa não é apagada nem entra no teste.")
        }
        .listRowBackground(Brand.surface)
    }

    private var running: some View {
        Section {
            HStack(spacing: 12) {
                ProgressView()
                Text(test.status)
            }
            if !test.latest.isEmpty {
                Text(test.latest).foregroundStyle(Brand.secondaryText)
            }
            LabeledContent("Temperatura", value: ProcessInfo.processInfo.thermalState.label)
            Button("Terminar", role: .destructive) { test.stop() }
        }
        .listRowBackground(Brand.surface)
    }

    private var results: some View {
        Section {
            ForEach(test.summary, id: \.self) { Text($0) }
            if let report = test.report {
                ShareLink(item: report) { Label("Enviar relatório", systemImage: "square.and.arrow.up") }
            }
        } header: {
            Text("Resultado")
        } footer: {
            Text("O relatório tem as frases, os erros e as medidas. No teste com microfone, também tem o que foi dito por perto.")
        }
        .listRowBackground(Brand.surface)
    }
}
