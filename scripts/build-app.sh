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

# Sign with a stable keychain identity so macOS privacy grants (Input Monitoring,
# Accessibility) survive rebuilds. An ad-hoc signature changes with every build.
# SIGN_IDENTITY overrides the choice; SIGN_IDENTITY=- forces ad-hoc signing.
sign_identity="${SIGN_IDENTITY:-}"
if [[ -z "$sign_identity" ]]; then
  identities="$(security find-identity -v -p codesigning 2>/dev/null || true)"
  for kind in "Apple Development" "Developer ID Application"; do
    sign_identity="$(awk -v kind="\"$kind:" 'index($0, kind) { print $2; exit }' <<<"$identities")"
    [[ -n "$sign_identity" ]] && break
  done
fi
if [[ -z "$sign_identity" || "$sign_identity" == "-" ]]; then
  codesign --force --sign - "$app_bundle"
  signed_with="ad-hoc; privacy grants reset on each rebuild"
else
  codesign --force --sign "$sign_identity" "$app_bundle"
  signed_with="$(codesign -dvv "$app_bundle" 2>&1 | awk -F= '/^Authority=/ && !seen++ { print $2 }')"
fi
codesign --verify --strict "$app_bundle"
printf 'Built %s (%s), signed: %s. Notarization is a separate release step.\n' "$app_bundle" "$archs" "$signed_with"
