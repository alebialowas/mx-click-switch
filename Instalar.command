#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
dest="$HOME/Library/Application Support/MXClickSwitch"
agents="$HOME/Library/LaunchAgents"
label=local.mxclickswitch.agent
plist="$agents/$label.plist"
"MX Click Switch.app/Contents/MacOS/MXClickSwitch" --self-test
echo 'Instala para iniciar automaticamente ao entrar na sessão do macOS.'
echo 'Faça antes o diagnóstico, teste manual de troca e simulação nos três Macs.'
read -r -p 'Modo: digite REAL para ativar trocas, ou Enter para manter simulação: ' mode
if [ "$mode" = REAL ]; then
  "MX Click Switch.app/Contents/MacOS/MXClickSwitch" --enable
else
  "MX Click Switch.app/Contents/MacOS/MXClickSwitch" --simulate
fi
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
mkdir -p "$dest" "$agents"
chmod 700 "$dest"
ditto "MX Click Switch.app" "$dest/MX Click Switch.app"
cp config.json "$dest/config.json"
chmod 600 "$dest/config.json"
rm -f "$plist"
plutil -create xml1 "$plist"
plutil -insert Label -string "$label" "$plist"
plutil -insert ProgramArguments -xml '<array/>' "$plist"
plutil -insert ProgramArguments.0 -string "$dest/MX Click Switch.app/Contents/MacOS/MXClickSwitch" "$plist"
plutil -insert RunAtLoad -bool YES "$plist"
plutil -insert StandardOutPath -string "$dest/agent.log" "$plist"
plutil -insert StandardErrorPath -string "$dest/agent.log" "$plist"
plutil -insert ProcessType -string Interactive "$plist"
launchctl bootstrap "gui/$(id -u)" "$plist"
echo "Instalado. Logs: $dest/agent.log"
echo "Se houver erro de permissão, autorize o app e o mxswitch no caminho instalado."
echo 'Execute este instalador novamente após autorizar. Configurar novamente repõe a simulação.'
read -r -p 'Pressione Enter para fechar. ' unused
