<div align="center">

<img src="docs/icone.png" width="112" alt="Ícone do Transcreve: um balão rosa de som e um balão azul de texto">

# Transcreve

**O que as pessoas falam, em letra grande na tela do iPhone.**<br>
Em português, na hora e sem o áudio sair do aparelho.

[![Compilação](https://github.com/FelipeLima91/transcreve/actions/workflows/build.yml/badge.svg?branch=main)](https://github.com/FelipeLima91/transcreve/actions/workflows/build.yml)
![iOS 17 ou mais novo](https://img.shields.io/badge/iOS-17%2B-1D5FE8)
![SwiftUI](https://img.shields.io/badge/SwiftUI-D6125F)
![Funciona sem internet](https://img.shields.io/badge/funciona-sem%20internet-8A1FA8)

[Recursos](#recursos) · [Instalar](#instalar-no-iphone) · [Como usar](#como-usar) · [Privacidade](#privacidade) · [Desenvolvimento](#desenvolvimento)

</div>

<table>
  <tr>
    <td align="center"><img src="docs/ouvindo.png" width="200" alt="Tela principal com a conversa em letra grande e o topo rosa"></td>
    <td align="center"><img src="docs/escrever.png" width="200" alt="Tela dividida: a conversa em cima, a resposta e o teclado embaixo"></td>
    <td align="center"><img src="docs/falando.png" width="200" alt="iPhone lendo a resposta, com a palavra dita marcada em azul"></td>
    <td align="center"><img src="docs/conversa.png" width="200" alt="Lista de falas com botões para copiar, salvar e enviar"></td>
  </tr>
  <tr>
    <td align="center"><b>Ouve</b></td>
    <td align="center"><b>Escreve</b></td>
    <td align="center"><b>Fala por você</b></td>
    <td align="center"><b>Guarda o que importa</b></td>
  </tr>
</table>

O Transcreve ajuda pessoas surdas ou com perda auditiva em conversas presenciais. Você abre o app, ele já está ouvindo, e a fala vira texto.

## Recursos

- **Abre ouvindo.** Volta sozinho depois de uma ligação ou quando você retorna ao app.
- **Texto na hora.** O reconhecimento do iPhone mostra as palavras, e o Whisper corrige logo depois.
- **Resposta em voz alta.** Você escreve, o iPhone lê e marca cada palavra dita.
- **Vibra quando alguém fala**, depois de 5 segundos de silêncio.
- **Ignora barulho** e mostra o nome de sons comuns, como música e batidas. Vozes da TV ainda viram texto.
- **Aprende seus nomes**, lugares e siglas, e troca erros que se repetem.
- **Avisa se o iPhone esquentar** e passa a gastar menos.
- **Letra de 20 a 72 pontos**, com fundo claro ou escuro.

## Instalar no iPhone

Você precisa de um Mac com **Xcode 16** ou mais novo e de um iPhone com **iOS 17** ou mais novo.

1. Clone o repositório e abra `Transcreve.xcodeproj`:

   ```bash
   git clone https://github.com/FelipeLima91/transcreve.git
   open transcreve/Transcreve.xcodeproj
   ```

2. Em **Xcode > Settings > Accounts**, entre com seu Apple ID.
3. No alvo **Transcreve > Signing & Capabilities**, escolha seu time. O Personal Team serve.
4. Conecte o iPhone por USB, selecione-o no topo do Xcode e aperte **Cmd + R**.
5. No iPhone, ative **Ajustes > Privacidade e Segurança > Modo de Desenvolvedor**.

Na primeira abertura o app baixa o modelo de voz, de até 626 MB. Use Wi-Fi. Depois disso, funciona sem internet.

<details>
<summary><b>Problemas comuns</b></summary>
<br>

| O que aconteceu | O que fazer |
|---|---|
| O Xcode diz que o identificador já está em uso | Troque `br.com.transcreve.app` por um seu |
| O iPhone não confia no desenvolvedor | **Ajustes > Geral > VPN e Gerenciamento de Dispositivo** |
| O app parou de abrir depois de 7 dias | É o limite da conta Apple gratuita. Repita o passo 4; a conversa de até 48 horas e o modelo continuam no iPhone |
| As palavras demoram a aparecer | Libere o **Reconhecimento de Fala** e ative o **Ditado** em português em **Ajustes > Geral > Teclado** |
| O texto atrasa ou o iPhone esquenta | Escolha **Apple antigo, sem Whisper** ou um modelo mais leve nos Ajustes do app |

</details>

## Como usar

| Para | Faça |
|---|---|
| **Ler a conversa** | Abra o app e deixe o iPhone perto de quem fala |
| **Responder** | Toque na tela para abrir o teclado, digite e toque em **Falar** |
| **Dar mais espaço ao texto** | Arraste a barrinha do meio da tela dividida |
| **Guardar uma fala** | Toque no ícone de compartilhar e use **Copiar**, **Salvar** ou **Enviar** |
| **Acertar um nome** | Cadastre em **Ajustes > Minhas palavras** |
| **Corrigir um erro que se repete** | Cadastre em **Ajustes > Correções automáticas** |
| **Ver quanto o texto demora** | Abra **Ajustes > Velocidade** |

### O que as cores dizem

| Cor | Significado |
|---|---|
| **Rosa** | O iPhone está ouvindo |
| **Azul** | O iPhone está falando |
| **Lilás** | Texto que ainda pode mudar |
| **Sem luz** | O microfone está desligado |

O estado também aparece sempre escrito no topo da tela.

### Modelos de voz

| iPhone | Modelo inicial |
|---|---|
| 13 ou mais novo | Large v3 Turbo, o mais preciso |
| 12 | Small, equilibrado |
| XS, XR, 11 e SE 2 | Base, o mais rápido |

Dá para trocar nos Ajustes do app, entre os modelos compatíveis com o aparelho. As opções **Apple novo** (iOS 26) e **Apple antigo** dispensam o Whisper e devem esquentar menos. O novo está em teste: a versão de ditado dele perdeu frases inteiras no Mac, então o app só usa a versão principal, se ela tiver português no aparelho.

## Privacidade

- O áudio **não é gravado nem enviado**.
- O texto fica só no iPhone e é apagado **depois de 48 horas**, ou antes, se você quiser. Com o app fechado, ele é apagado na próxima abertura. Ao reabrir o app, a conversa anterior fica oculta até você deslizar para cima.
- A internet serve apenas para baixar o modelo de voz.
- Não há cadastro, anúncios nem rastreamento.

Leia o [texto completo](App/Privacidade.txt), que também está nos Ajustes do app.

## Desenvolvimento

O app é feito em SwiftUI. O [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift) já vem em `Pacotes/`, então o projeto compila sem baixar dependências.

```mermaid
flowchart LR
    M[Microfone] --> R[Reconhecimento<br>do iPhone]
    M --> S[Separa as falas]
    S --> B[Descarta barulho]
    B --> W[Whisper]
    R -->|na hora| T[Texto na tela]
    W -->|corrige| T
```

<details>
<summary><b>O que faz cada arquivo</b></summary>
<br>

| Arquivo em `App/` | Função |
|---|---|
| **Áudio e transcrição** | |
| `MicrophoneCapture.swift` | Microfone, conversão para 16 kHz e interrupções |
| `SpeechSegmenter.swift` | Detecta voz pelo volume e separa as falas |
| `NoiseGate.swift` | Separa voz de barulho e dá nome ao som |
| `GhostText.swift` | Frases que o Whisper inventa no silêncio |
| `LiveTranscriber.swift` | Rascunho na hora, com o reconhecimento do iPhone |
| `SpeechModel.swift` | Download e uso do WhisperKit |
| `QualityTest.swift` | Teste automático e relatório |
| `QualityScore.swift` | Compara o que foi dito com o que foi escrito |
| `NewAppleTranscriber.swift` | Motor novo da Apple, do iOS 26 |
| `VoicePlayer.swift` | Leitura do texto com a voz do iPhone |
| **Dados e estado** | |
| `TranscriptionStore.swift` | Estado do app, prévia e texto final |
| `TranscriptLine.swift` | Uma fala e o prazo de 48 horas |
| `Vocabulary.swift` | Palavras e correções da pessoa |
| `SpeedMeter.swift` | Mede a demora do texto e decide quando avisar |
| **Telas** | |
| `TranscriptView.swift` | Tela principal |
| `ReplyView.swift` | Resposta em letra grande e em voz alta |
| `ExportView.swift` | Copiar, salvar ou enviar falas |
| `SettingsView.swift` | Ajustes |
| `VocabularyViews.swift` | Palavras, correções, privacidade e licenças |
| `StatusHeader.swift` | Topo que diz se o iPhone está ouvindo |
| `StatusGlow.swift` | Cor do topo e barras que mostram o som chegando |
| `LoadBadge.swift` | Aviso de iPhone quente ou sobrecarregado |
| `Brand.swift` | Cores, botões e símbolo do app |

</details>

### Testes

No Mac, na pasta do projeto:

```bash
swiftc App/SpeechSegmenter.swift App/SpeedMeter.swift \
  App/TranscriptLine.swift App/Vocabulary.swift App/GhostText.swift App/QualityScore.swift \
  Tests/main.swift -o /tmp/testes && /tmp/testes
```

No GitHub Actions há dois workflows:

- **Compilar app iPhone:** a cada push, roda os testes, inclusive o de voz com barulho, compila o app e guarda um IPA sem assinatura.
- **Fotografar telas:** iniciado à mão, abre o app no simulador e guarda uma foto de cada tela.

O segundo também roda o teste automático do app no simulador, com o modelo Base, e mostra o relatório.

### Teste de qualidade no iPhone

**Ajustes > Teste automático** fala frases conhecidas, compara com o texto que saiu e gera um relatório com erros, demora, temperatura, processador, memória e bateria. Dá para comparar o reconhecimento da Apple com o Whisper.

Para testar também o microfone, escolha **Som: Microfone** e faça o Mac falar as mesmas frases:

```bash
Scripts/falar.sh 3   # repete 3 vezes
```

Para comparar com outro app, como o Transcrição Instantânea do Google, toque o mesmo som para os dois e cole o texto dele em **Ajustes > Comparar com outro app**.

As próximas ideias estão no [BACKLOG.md](BACKLOG.md).

## Créditos

O Transcreve usa o [Whisper](https://github.com/openai/whisper), da OpenAI, o [WhisperKit](https://github.com/argmaxinc/argmax-oss-swift), da Argmax, e o [swift-transformers](https://github.com/huggingface/swift-transformers), da Hugging Face. As licenças estão em [App/Licencas.txt](App/Licencas.txt).
