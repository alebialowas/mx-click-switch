#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
echo 'O teclado deve estar conectado a este Mac. O teste troca o canal de verdade.'
read -r -p 'Canal de destino, com outro Mac acordado (1, 2 ou 3): ' channel
case "$channel" in 1|2|3) ;; *) echo 'Canal inválido.'; exit 1 ;; esac
"MX Click Switch.app/Contents/Resources/mxswitch" \
  --config "$PWD/MX Click Switch.app/Contents/Resources/mxswitch.conf" \
  --direct --verbose --name 'MX MCHNCL' --name 'MX Mechanical' "$channel"
echo 'Confirme que o teclado digita no destino. As teclas 1/2/3 permitem voltar manualmente.'
read -r -p 'Pressione Enter para fechar. ' unused
