#!/bin/bash
set -euo pipefail
launchctl bootout "gui/$(id -u)/local.mxclickswitch.agent" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/local.mxclickswitch.agent.plist"
echo 'Início automático removido. Aplicativo e configuração preservados em:'
echo "$HOME/Library/Application Support/MXClickSwitch"
read -r -p 'Pressione Enter para fechar. ' unused
