#!/bin/bash
# Run from a normal Terminal with GitHub CLI authentication.
# Never reads signing credentials. Publishes only a verified, notarized archive.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' App/Info.plist)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Invalid release version'; exit 1; }
tag="v${version}"
archive="dist/MicButton-${version}-macos-universal.zip"
app_bundle="build/release/MicButton.app"
notes="docs/releases/${tag}.md"
[[ -f "$archive" && -f "$notes" && -f "${app_bundle}.source.sha256" ]] || {
  echo 'Missing notarized archive, release notes, or source fingerprint. Finish release preparation first.'; exit 1;
}
python3 scripts/check-public.py
shasum -a 256 -c "${app_bundle}.source.sha256"
codesign --verify --deep --strict "$app_bundle"
xcrun stapler validate "$app_bundle"
spctl --assess --type execute --verbose=2 "$app_bundle"

# Verify the actual zip, not just the adjacent build.
verify_dir=$(mktemp -d)
trap 'rm -rf "$verify_dir"' EXIT
ditto -x -k "$archive" "$verify_dir"
codesign --verify --deep --strict "$verify_dir/MicButton.app"
xcrun stapler validate "$verify_dir/MicButton.app"
spctl --assess --type execute "$verify_dir/MicButton.app"
cmp "$app_bundle/Contents/MacOS/MicButton" "$verify_dir/MicButton.app/Contents/MacOS/MicButton"
cmp "$app_bundle/Contents/Info.plist" "$verify_dir/MicButton.app/Contents/Info.plist"
make test

repository=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
printf 'Publishing %s to %s\n' "$tag" "$repository"
if gh release view "$tag" --repo "$repository" >/dev/null 2>&1; then
  echo 'Release already exists. Inspect it before changing published assets.'; exit 1;
fi
[[ "$(git branch --show-current)" == main ]] || { echo 'Switch to the intended main branch first.'; exit 1; }
if git rev-parse --verify "refs/tags/$tag" >/dev/null 2>&1; then
  echo 'Tag already exists. Inspect it before retrying publication.'; exit 1;
fi

# Explicit public source allowlist; never add build output, raw logs, or keys.
git add .github .gitignore App LICENSE Makefile README.md Tests docs scripts \
  bt-probe-info.plist bt_probe.m mic_probe.c rfcomm_probe.m
python3 scripts/check-public.py
git diff --cached --check
if ! git diff --cached --quiet; then
  git commit -m "Release MicButton ${version}: configurable receiver button mapping"
fi
commit=$(git rev-parse HEAD)
git tag -a "$tag" -m "MicButton ${version}"
git push -u origin main
git push origin "$tag"
(cd dist && shasum -a 256 "MicButton-${version}-macos-universal.zip" > SHA256SUMS)
gh release create "$tag" "$archive" dist/SHA256SUMS --repo "$repository" \
  --verify-tag --prerelease --title "MicButton ${version}" --notes-file "$notes" --target "$commit"
gh release view "$tag" --repo "$repository" --json url,assets,isDraft,isPrerelease
