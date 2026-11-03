# Releasing MicButton

The direct-download target is Developer ID, not the Mac App Store. The app uses no restricted entitlements and needs no App Store provisioning profile. Input Monitoring and Accessibility are granted by each user.

1. Update version/build in `App/Info.plist`.
2. Run `make test`, `python3 scripts/check-public.py`, and `ARCHS="arm64 x86_64" make app`.
3. Test on a Mac. Record the exact runtime checks and remaining limits in release notes.
4. Sign `build/MicButton.app` with Developer ID Application, hardened runtime, and a secure timestamp. Verify before submission.
5. Submit to Apple’s notarization service, wait for acceptance, staple the ticket, and validate with Gatekeeper.
6. Zip the **stapled app** as `MicButton-VERSION-macos-universal.zip`.
7. Generate `SHA256SUMS`, tag the source used to build the binary, and attach the archive and checksum to a GitHub Release.
8. Verify published assets and the release link. Never describe a pending or rejected submission as notarized.

The notarize MCP plugin supports signing and verification through `sign`, `inspect_code_signature`, `notarize_and_staple`, and `gatekeeper`. Store its credential profile and signing keys outside the repo. This project ships no credential profile, private identity, or automated signing workflow for untrusted PRs.

GitHub Actions creates unsigned development artifacts. GitHub Releases hosts downloadable app archives; GitHub Packages has no native macOS application-package registry.

The Developer ID certificate and Team ID are public metadata embedded in a signed app. Private keys, API credentials, signing exports, passwords, and raw logs must never be release assets. Back up your private key securely outside the repo; the certificate alone cannot replace it.
