# Transcreve

App de iPhone que mostra em texto grande o que as pessoas falam, em português. A transcrição usa o [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) e roda no próprio aparelho.

Em **Escrever**, a tela se divide: a transcrição continua em cima e você digita em letra grande embaixo. Arraste a barrinha do meio para mudar o tamanho das partes. Toque em **Falar** para o iPhone ler em voz alta. Cada palavra fica marcada na hora em que é dita, e o app avisa e vibra quando termina. O microfone fica ligado enquanto você digita e só desliga durante a leitura.

Cada fala é apagada do app 48 horas depois. Para guardar, toque no ícone de compartilhar, escolha as falas e use **Copiar**, **Salvar** ou **Enviar**.

## Instalar no iPhone

Precisa de Xcode 16 ou mais novo e iPhone com iOS 17 ou mais novo.

1. Clone o repositório e abra `Transcreve.xcodeproj`. O WhisperKit já vem junto, em `Pacotes/`, então o Xcode não precisa baixar nada.
2. Em **Xcode > Settings > Accounts**, entre com seu Apple ID.
3. No alvo **Transcreve > Signing & Capabilities**, escolha seu time (Personal Team serve).
4. Se o Xcode disser que o identificador já está em uso, troque `br.com.transcreve.app` por um seu.
5. Conecte o iPhone por USB, selecione-o no topo e aperte **Cmd + R**.
6. No iPhone, ative **Ajustes > Privacidade e Segurança > Modo de Desenvolvedor** e, se pedir, confie no desenvolvedor em **Ajustes > Geral > VPN e Gerenciamento de Dispositivo**.

Com conta Apple gratuita o app expira em 7 dias. Repita o passo 5; a conversa e o modelo continuam no iPhone.

Na primeira abertura o app baixa o modelo de voz. Use Wi-Fi. Depois disso funciona sem internet.

## Ajustar ao seu dia a dia

- **Minhas palavras:** nomes, lugares e siglas que o app deve acertar.
- **Correções automáticas:** "quando escrever X, troque por Y", só para palavras inteiras.
- **Ignorar barulho:** não escreve sons que claramente não são voz. Vozes da TV ainda aparecem.

## Modelos

| iPhone | Modelo inicial |
|---|---|
| 13 ou mais novo | Large v3 Turbo comprimido (626 MB) |
| 12 | Small |
| XS, XR, 11, SE 2 | Base |

A troca é feita nos Ajustes do app.

## Privacidade

O texto completo está em [App/Privacidade.txt](App/Privacidade.txt) e em **Ajustes > Privacidade**.

O áudio não é gravado nem enviado. O reconhecimento do iPhone, que mostra as palavras na hora, é usado só no modo que roda no aparelho. O texto da conversa fica salvo só no iPhone por até 48 horas, ou até você apagar. Se o app estiver fechado quando o prazo vencer, o texto é apagado na próxima abertura. A internet é usada apenas para baixar o modelo.

## Telas

O app abre já ouvindo. Ao sair, o microfone desliga; ao voltar, ou depois de uma ligação, ele liga sozinho. O botão de pausa no topo é opcional.

Rosa é som, azul é texto e lilás é o som virando texto. A luz do topo fica rosa com o microfone ligado, azul quando o iPhone fala e apagada com o microfone desligado. As bolinhas acendem com o volume da voz. O estado também aparece escrito.

Se o iPhone esquentar ou não acompanhar a conversa, um aviso aparece abaixo do topo e some sozinho. Em **Ajustes > Velocidade** dá para ver quanto o texto demora em cada modelo.

O workflow **Fotografar telas** abre o app no simulador e guarda uma foto de cada tela.

## Código

| Arquivo | Função |
|---|---|
| `MicrophoneCapture.swift` | Microfone, conversão para 16 kHz, interrupções |
| `SpeechSegmenter.swift` | Detecta voz e separa as falas |
| `LiveTranscriber.swift` | Rascunho na hora, com o reconhecimento do iPhone |
| `SpeechModel.swift` | Download e uso do WhisperKit |
| `TranscriptLine.swift` | Uma fala e o prazo de 48 horas |
| `TranscriptionStore.swift` | Estado do app, prévia e texto final |
| `TranscriptView.swift` | Tela principal |
| `StatusHeader.swift` | Topo que diz se o iPhone está ouvindo |
| `StatusGlow.swift` | Luz e bolinhas que mostram se ele ouve ou fala |
| `SpeedMeter.swift` | Mede a demora do texto e decide quando avisar |
| `LoadBadge.swift` | Aviso de iPhone quente ou sobrecarregado |
| `NoiseGate.swift` | Descarta trechos que são só barulho |
| `Vocabulary.swift` | Palavras e correções da pessoa |
| `VocabularyViews.swift` | Telas de palavras, correções e textos longos |
| `Brand.swift` | Cores, botões e símbolo do app |
| `ExportView.swift` | Copiar, salvar ou enviar falas |
| `ReplyView.swift` | Resposta em letra grande e em voz alta |
| `VoicePlayer.swift` | Leitura do texto com a voz do iPhone |

Para testar a separação de falas e o prazo de 48 horas no Mac:

```bash
swiftc App/SpeechSegmenter.swift App/SpeedMeter.swift App/TranscriptLine.swift App/Vocabulary.swift Tests/main.swift -o /tmp/testes && /tmp/testes
```

A cada push, o GitHub Actions roda esse teste, compila o app e guarda um IPA sem assinatura.
