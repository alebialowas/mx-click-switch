#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="MX Click Switch.app/Contents"
if [ -n "${MXCLICK_BUILD_DIR:-}" ]; then
  build_dir="$MXCLICK_BUILD_DIR"
else
  build_dir="$(mktemp -d "${TMPDIR:-/tmp}/mxclick-build.XXXXXX")"
  trap 'rm -rf "$build_dir"' EXIT
fi
mkdir -p "$app/MacOS" "$app/Resources" "$build_dir"
for arch in arm64 x86_64; do
  xcrun swiftc -O -target "$arch-apple-macos13.0" -module-cache-path "$build_dir/cache" \
    MXClickSwitch.swift -o "$build_dir/MXClickSwitch-$arch" -framework IOKit -framework CoreGraphics
  xcrun clang -O2 -Wall -arch "$arch" -mmacosx-version-min=13.0 \
    third_party/mxswitch.c -o "$build_dir/mxswitch-$arch" \
    -framework IOKit -framework CoreFoundation -framework CoreGraphics
done
xcrun lipo -create "$build_dir/MXClickSwitch-arm64" "$build_dir/MXClickSwitch-x86_64" -output "$app/MacOS/MXClickSwitch"
xcrun lipo -create "$build_dir/mxswitch-arm64" "$build_dir/mxswitch-x86_64" -output "$app/Resources/mxswitch"
cp third_party/LICENSE "$app/Resources/mxswitch-LICENSE"
printf '# Isolated configuration for MX Click Switch.\n' > "$app/Resources/mxswitch.conf"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.mxclickswitch.agent</string>
<key>CFBundleName</key><string>MX Click Switch</string>
<key>CFBundleExecutable</key><string>MXClickSwitch</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSInputMonitoringUsageDescription</key><string>Detectar cliques locais para transferir o teclado a este Mac.</string>
<key>NSLocalNetworkUsageDescription</key><string>Avisar os outros Macs para transferir o teclado ao computador que recebeu o clique.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app/Resources/mxswitch"
codesign --force --sign - "MX Click Switch.app"
"$app/MacOS/MXClickSwitch" --self-test
echo 'Compilação concluída: macOS 13+, Intel e Apple Silicon.'
