#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --enable
echo 'Troca automática ATIVA enquanto esta janela permanecer aberta.'
echo 'Execute Ativar-agora.command também nos outros dois Macs.'
echo 'Para parar, pressione Ctrl+C. Não execute junto com a versão instalada.'
exec "MX Click Switch.app/Contents/MacOS/MXClickSwitch"
