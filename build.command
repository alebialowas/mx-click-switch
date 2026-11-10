#!/bin/bash
# Gera "MX Click Switch.app" (barra de menus + agente + mxswitch), Intel e Apple Silicon.
set -euo pipefail
cd "$(dirname "$0")"
# Clone ou pull pelo GitHub pode chegar sem o bit executável.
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
bundle="MX Click Switch.app"
app="$bundle/Contents"
if [ -n "${MXCLICK_BUILD_DIR:-}" ]; then
  build_dir="$MXCLICK_BUILD_DIR"
else
  build_dir="$(mktemp -d "${TMPDIR:-/tmp}/mxclick-build.XXXXXX")"
  trap 'rm -rf "$build_dir"' EXIT
fi
rm -rf "$bundle"
mkdir -p "$app/MacOS" "$app/Resources" "$build_dir"
for arch in arm64 x86_64; do
  # Agente (sem interface): detector de cliques, UDP e acionamento da troca.
  xcrun swiftc -O -target "$arch-apple-macos13.0" -module-cache-path "$build_dir/cache" \
    MXClickSwitch.swift -o "$build_dir/MXClickSwitch-$arch" -framework IOKit -framework CoreGraphics
  # App da barra de menus e assistente de configuração.
  xcrun swiftc -O -parse-as-library -target "$arch-apple-macos13.0" -module-cache-path "$build_dir/cache" \
    App/Core.swift App/Updates.swift App/MenuApp.swift App/SetupView.swift -o "$build_dir/Menu-$arch" \
    -framework AppKit -framework SwiftUI -framework ServiceManagement -framework CoreGraphics
  xcrun clang -O2 -Wall -arch "$arch" -mmacosx-version-min=13.0 \
    third_party/mxswitch.c -o "$build_dir/mxswitch-$arch" \
    -framework IOKit -framework CoreFoundation -framework CoreGraphics
done
xcrun lipo -create "$build_dir/Menu-arm64" "$build_dir/Menu-x86_64" -output "$app/MacOS/MX Click Switch"
xcrun lipo -create "$build_dir/MXClickSwitch-arm64" "$build_dir/MXClickSwitch-x86_64" -output "$app/MacOS/MXClickSwitch"
xcrun lipo -create "$build_dir/mxswitch-arm64" "$build_dir/mxswitch-x86_64" -output "$app/Resources/mxswitch"
cp third_party/LICENSE "$app/Resources/mxswitch-LICENSE"
printf '# Isolated configuration for MX Click Switch.\n' > "$app/Resources/mxswitch.conf"
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mxclickswitch</string>
<key>CFBundleName</key><string>MX Click Switch</string>
<key>CFBundleDisplayName</key><string>MX Click Switch</string>
<key>CFBundleExecutable</key><string>MX Click Switch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSInputMonitoringUsageDescription</key><string>Detectar cliques locais para transferir o teclado a este Mac.</string>
<key>NSLocalNetworkUsageDescription</key><string>Avisar os outros Macs para transferir o teclado ao computador que recebeu o clique.</string>
</dict></plist>
PLIST
# Assinatura ad-hoc: de dentro para fora; identificadores fixos para o Monitoramento de Entrada.
codesign --force --sign - --identifier local.mxclickswitch.mxswitch "$app/Resources/mxswitch"
codesign --force --sign - --identifier local.mxclickswitch.agent "$app/MacOS/MXClickSwitch"
codesign --force --sign - "$bundle"
codesign --verify --deep --strict "$bundle" || echo "Aviso: codesign --verify reclamou da assinatura; o app ainda pode funcionar localmente."
"$app/MacOS/MXClickSwitch" --self-test
echo "Compilação concluída: $bundle $version, macOS 13+, Intel e Apple Silicon."
