#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app_bundle="${APP_OUTPUT:-build/MicButton.app}"
mkdir -p "$app_bundle/Contents/MacOS" "$app_bundle/Contents/Resources" build/module-cache
cp App/Info.plist "$app_bundle/Contents/Info.plist"
cp LICENSE "$app_bundle/Contents/Resources/LICENSE.txt"
archs="${ARCHS:-$(uname -m)}"
for architecture in $archs; do
  xcrun swiftc -swift-version 5 -O -warnings-as-errors -target "${architecture}-apple-macosx13.0" \
    -module-cache-path build/module-cache -import-objc-header App/Bridging.h \
    App/Shortcut.swift App/KeyboardEmitter.swift App/Receiver.swift App/main.swift \
    -framework AppKit -framework IOKit -framework ApplicationServices -framework ServiceManagement \
    -o "build/MicButton-${architecture}"
done
if [[ "$archs" == *" "* ]]; then
  binaries=()
  for architecture in $archs; do binaries+=("build/MicButton-${architecture}"); done
  xcrun lipo -create "${binaries[@]}" -output "$app_bundle/Contents/MacOS/MicButton"
else
  cp "build/MicButton-${archs}" "$app_bundle/Contents/MacOS/MicButton"
fi
shasum -a 256 App/*.swift App/Bridging.h App/Info.plist scripts/build-app.sh LICENSE > "${app_bundle}.source.sha256"
printf 'Built %s (%s). Developer ID signing and notarization are separate release steps.\n' "$app_bundle" "$archs"
