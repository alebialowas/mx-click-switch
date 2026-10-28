#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
read -r -p 'Canal deste Mac no teclado (1, 2 ou 3): ' channel
read -r -p 'Nome MagicDNS ou IPv4 do Mac no canal 1: ' mac1
read -r -p 'Nome MagicDNS ou IPv4 do Mac no canal 2: ' mac2
read -r -p 'Nome MagicDNS ou IPv4 do Mac no canal 3: ' mac3
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --configure "$channel" "$mac1" "$mac2" "$mac3"
echo 'Pronto. Use os mesmos três endereços nas outras cópias deste pacote.'
read -r -p 'Pressione Enter para fechar. ' unused
