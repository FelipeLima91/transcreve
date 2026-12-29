#!/bin/bash
# Faz o Mac falar as frases do teste em voz alta, para o iPhone ouvir pelo
# microfone. No app: Ajustes > Teste automático > Som: Microfone > Começar.
#
# Uso: Scripts/falar.sh [rodadas]
set -euo pipefail

rodadas=${1:-1}
frases="$(cd "$(dirname "$0")/.." && pwd)/App/FrasesTeste.txt"
voz=$(say -v '?' | awk '$0 ~ /pt_BR/ { sub(/ +pt_BR.*/, ""); print; if ($0 ~ /^Luciana/) exit }' | tail -1)
if [ -z "$voz" ]; then
  echo "Baixe uma voz em português em Ajustes do Sistema > Acessibilidade > Conteúdo Falado." >&2
  exit 1
fi

echo "Voz: $voz. Começa em 3 segundos."
sleep 3
for ((rodada = 1; rodada <= rodadas; rodada++)); do
  while IFS= read -r frase; do
    [ -n "$frase" ] || continue
    echo "$rodada: $frase"
    say -v "$voz" "$frase" </dev/null
    sleep 2
  done <"$frases"
done
echo "Pronto. Espere uns 5 segundos e toque em Terminar no iPhone."
