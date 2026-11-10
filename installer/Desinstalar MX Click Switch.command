#!/bin/bash
# Remove o MX Click Switch deste Mac (app, agente, início automático e, se quiser, configuração).
set -uo pipefail
label=local.mxclickswitch.agent
app="/Applications/MX Click Switch.app"
support="$HOME/Library/Application Support/MXClickSwitch"
echo 'Isto remove o MX Click Switch deste Mac.'
read -r -p 'Digite SIM para continuar: ' ok
[ "$ok" = SIM ] || { echo 'Nada foi alterado.'; exit 0; }
launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
rm -f "$HOME/Library/LaunchAgents/$label.plist"
pkill -x 'MX Click Switch' 2>/dev/null || true
if [ -d "$app" ]; then
  echo 'O macOS pode pedir a senha de administrador para remover o app de Aplicativos.'
  sudo rm -rf "$app"
  sudo pkgutil --forget local.mxclickswitch.pkg >/dev/null 2>&1 || true
fi
read -r -p 'Apagar também configuração, segredo e logs? Digite SIM para apagar: ' wipe
if [ "$wipe" = SIM ]; then rm -rf "$support"; echo 'Configuração apagada.'; else echo "Configuração preservada em: $support"; fi
echo 'Pronto. Se quiser, remova MX Click Switch de Ajustes > Privacidade e Segurança > Monitoramento de Entrada.'
read -r -p 'Pressione Enter para fechar. ' unused
