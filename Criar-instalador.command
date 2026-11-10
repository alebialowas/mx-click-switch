#!/bin/bash
# Gera dist/Instalar MX Click Switch.pkg e dist/MX-Click-Switch-VERSAO.dmg (pkg + desinstalador + instruções).
set -euo pipefail
cd "$(dirname "$0")"
# Clone ou pull pelo GitHub pode chegar sem o bit executável; o pkgbuild exige preinstall/postinstall com +x.
chmod +x ./*.command
chmod +x ./installer/*.command
chmod +x ./installer/scripts/*
# Fonte única: MXCLICK_VERSION (CI) ou o arquivo VERSION.
if [ -n "${MXCLICK_VERSION:-}" ]; then
  version="$MXCLICK_VERSION"
else
  version=$(tr -d '[:space:]' < VERSION)
fi
if ! [[ "$version" =~ ^[0-9]+([.][0-9]+)*$ ]]; then
  echo "Versão inválida em VERSION/MXCLICK_VERSION: ${version:-vazia}" >&2
  exit 1
fi
export MXCLICK_VERSION="$version"
./build.command
bundle="MX Click Switch.app"
built=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' "$bundle/Contents/Info.plist")
if [ "$built" != "$version" ]; then
  echo "A versão do app ($built) não confere com $version" >&2
  exit 1
fi
dist="$PWD/dist"
work="$(mktemp -d "${TMPDIR:-/tmp}/mxclick-pkg.XXXXXX")"
trap 'rm -rf "$work"' EXIT
rm -rf "$dist"
mkdir -p "$dist" "$work/root/Applications" "$work/dmg"
ditto "$bundle" "$work/root/Applications/$bundle"
# Sem isto o Installer pode "realocar" e atualizar outra cópia do app (por exemplo, a desta pasta).
pkgbuild --analyze --root "$work/root" "$work/component.plist"
plutil -replace 0.BundleIsRelocatable -bool NO "$work/component.plist"
pkgbuild --root "$work/root" --component-plist "$work/component.plist" \
  --scripts installer/scripts --identifier local.mxclickswitch.pkg --version "$version" \
  --install-location / "$work/component.pkg"
productbuild --package "$work/component.pkg" "$dist/Instalar MX Click Switch.pkg"
# Cópia com a versão no nome, para a pré-release no GitHub.
cp "$dist/Instalar MX Click Switch.pkg" "$dist/MX-Click-Switch-$version.pkg"
cp "$dist/Instalar MX Click Switch.pkg" "$work/dmg/"
cp "installer/Desinstalar MX Click Switch.command" "$work/dmg/"
chmod +x "$work/dmg/Desinstalar MX Click Switch.command"
cp installer/LEIA-ME.txt "$work/dmg/LEIA-ME.txt"
hdiutil create -volname "MX Click Switch" -srcfolder "$work/dmg" -ov -format UDZO \
  "$dist/MX-Click-Switch-$version.dmg" >/dev/null
# Alias estável: mesmo conteúdo, nome fixo.
cp "$dist/MX-Click-Switch-$version.dmg" "$dist/MX-Click-Switch.dmg"
echo
echo "Pronto:"
echo "  $dist/Instalar MX Click Switch.pkg"
echo "  $dist/MX-Click-Switch-$version.pkg"
echo "  $dist/MX-Click-Switch-$version.dmg"
echo "  $dist/MX-Click-Switch.dmg"
echo 'Copie o .dmg para os outros Macs. Sem assinatura Developer ID: veja LEIA-ME.md, seção Gatekeeper.'
