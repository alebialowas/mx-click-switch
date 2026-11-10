#!/bin/bash
set -uo pipefail
cd "$(dirname "$0")"
binary="$PWD/MX Click Switch.app/Contents/MacOS/MXClickSwitch"
"$binary" --permission
echo '--- Dispositivos Logitech vistos por este Mac (nome, página:uso) ---'
"$PWD/MX Click Switch.app/Contents/Resources/mxswitch" --list
echo '---'
"$binary" --probe
result=$?
if [ "$result" -ne 0 ]; then
  echo 'Conecte o teclado a este Mac e autorize Monitoramento de Entrada para:'
  echo "$PWD/MX Click Switch.app"
  echo "$PWD/MX Click Switch.app/Contents/Resources/mxswitch"
  echo 'No seletor +, use Command+Shift+G para colar o caminho do mxswitch.'
  open 'x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent'
  echo 'Feche e execute este diagnóstico novamente após autorizar.'
fi
read -r -p 'Pressione Enter para fechar. ' unused
exit "$result"
