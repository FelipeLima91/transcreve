# Backlog

Ideias para o app. Os itens marcados já estão no código.

## Esforço baixo

- [ ] **Aquecimento:** o iPhone 17 esquentou na primeira abertura, com um vídeo longo. As bolinhas do topo saíram e o app gasta menos quando está quente. Há também a opção de usar só o reconhecimento da Apple, sem Whisper. Falta repetir o teste no aparelho com as duas opções, fora da primeira abertura e sem cabo.
- [ ] **Teste de qualidade no iPhone:** usar **Ajustes > Teste automático** e comparar os modelos com o aparelho perto e longe de quem fala, com e sem barulho, e anotar as palavras erradas.
- [x] **Minhas palavras:** lista nos Ajustes com nomes, lugares e siglas, usada como dica para o modelo. Falta conferir no iPhone se a dica não piora as outras falas.
- [x] **Correções automáticas:** cadastrar "quando escrever X, troque por Y" para erros que se repetem. Trocar só palavras inteiras.

## Esforço médio

- [x] **Separar voz de barulho:** o classificador de sons do iPhone descarta trechos que são só barulho (`NoiseGate.swift`). Frases que o Whisper inventa, como "obrigado", só são descartadas se o áudio não parecer voz. Falta conferir em rua e restaurante.
- [ ] **Voz da TV:** ainda vira texto, porque também é voz. Avaliar depois do teste de qualidade.

## Esforço alto

- [ ] **Treinar o Whisper:** só se as opções acima não bastarem. Exige horas de áudio com o texto correto, autorização de quem foi gravado, placa de vídeo e conversão do modelo para o iPhone.
- [ ] **Saber quem está falando:** mostrar "Pessoa 1" e "Pessoa 2" em conversas de grupo, sem enviar o áudio para fora do iPhone. Na dúvida, não indicar ninguém, porque errar a pessoa confunde mais. Fazer depois do lançamento.

## Antes de publicar ou vender

- [x] **Tela de Licenças nos Ajustes:** incluir os textos de licença do Whisper (MIT, OpenAI), do WhisperKit (MIT, Argmax) e do swift-transformers (Apache 2.0, Hugging Face).
- [x] **Texto da política de privacidade:** em `App/Privacidade.txt` e nos Ajustes.
- [ ] **Página da política de privacidade:** publicar o texto num site, com um contato. A App Store pede o endereço.
- [ ] **Nome:** conferir se "Transcreve" está livre na App Store e no INPI.
- [ ] **Conta Apple Developer:** necessária para publicar na App Store.
- [x] **Manifesto de privacidade:** `App/PrivacyInfo.xcprivacy`, exigido pela Apple. A confirmação final vem no primeiro envio à App Store.
- [ ] **Compra dentro do app:** pagamento único com 7 dias grátis e botão de restaurar compra. Preço sugerido: R$ 49,90, a confirmar.
