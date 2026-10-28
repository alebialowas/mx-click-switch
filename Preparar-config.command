#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [ -f config.json ]; then
  echo 'config.json já existe; foi preservado.'
  exit 0
fi
umask 077
secret="$(/usr/bin/openssl rand -hex 32)"
sed "s/GERAR_SEGREDO_LOCAL/$secret/" config.example.json > config.json
echo 'config.json criado. Copie este mesmo arquivo para os outros Macs; ele não entra no Git.'
