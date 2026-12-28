# Backlog

Ideias para o app. Nada aqui foi feito ainda.

## Esforço baixo

- [ ] **Teste de qualidade no iPhone:** comparar os modelos com o aparelho perto e longe de quem fala, com e sem barulho, e anotar as palavras erradas.
- [ ] **Minhas palavras:** lista nos Ajustes com nomes, lugares e siglas, usada como dica para o modelo. Conferir se a dica não piora as outras falas.
- [ ] **Correções automáticas:** cadastrar "quando escrever X, troque por Y" para erros que se repetem. Trocar só palavras inteiras.

## Esforço médio

- [ ] **Separar voz de barulho:** hoje o app detecta fala só pelo volume (`SpeechSegmenter.swift`), então TV, rua e restaurante podem virar texto errado. Usar um detector de voz que rode no iPhone e comparar com o atual no teste de qualidade. Não pode perder respostas curtas, como "sim" e "não". Fazer antes de vender.

## Esforço alto

- [ ] **Treinar o Whisper:** só se as opções acima não bastarem. Exige horas de áudio com o texto correto, autorização de quem foi gravado, placa de vídeo e conversão do modelo para o iPhone.
- [ ] **Saber quem está falando:** mostrar "Pessoa 1" e "Pessoa 2" em conversas de grupo, sem enviar o áudio para fora do iPhone. Na dúvida, não indicar ninguém, porque errar a pessoa confunde mais. Fazer depois do lançamento.

## Antes de publicar ou vender

- [ ] **Tela de Licenças nos Ajustes:** incluir os textos de licença do Whisper (MIT, OpenAI), do WhisperKit (MIT, Argmax) e do swift-transformers (Apache 2.0, Hugging Face).
- [ ] **Política de privacidade:** criar a página exigida pela App Store.
- [ ] **Nome:** conferir se "Transcreve" está livre na App Store e no INPI.
- [ ] **Conta Apple Developer:** necessária para publicar na App Store.
- [ ] **Manifesto de privacidade:** criar o `PrivacyInfo.xcprivacy` exigido pela Apple, declarando o uso do `UserDefaults`, e conferir se as bibliotecas usadas têm o delas.
- [ ] **Compra dentro do app:** pagamento único com 7 dias grátis e botão de restaurar compra. Preço sugerido: R$ 49,90, a confirmar.
