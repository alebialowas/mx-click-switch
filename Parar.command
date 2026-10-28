#!/bin/bash
set -euo pipefail
launchctl bootout "gui/$(id -u)/local.mxclickswitch.agent" 2>/dev/null || true
echo 'Automação parada. Para impedir o início no próximo login, execute Desinstalar.command.'
read -r -p 'Pressione Enter para fechar. ' unused
