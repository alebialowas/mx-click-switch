#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --simulate
echo 'Simulação: mantenha esta janela aberta nos três Macs. Ctrl+C encerra.'
exec "MX Click Switch.app/Contents/MacOS/MXClickSwitch"
