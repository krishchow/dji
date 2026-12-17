# MicButton

A small macOS menu-bar app that maps a DJI Mic Mini transmitter’s **link-button click** to a configurable keyboard shortcut through its USB receiver.

- Record a key, a combination, or a modifier-only shortcut such as **Fn**.
- One click sends one press/release sequence; repeated reports are ignored.
- Pause/resume from the menu bar and reconnect without restarting.
- Optionally suppress the receiver’s original Volume Up action.
- Optional launch at login.
- Native AppKit. No network requests, audio recording, analytics, or third-party dependencies in the app.

## Install and use

Download the app archive from [GitHub Releases](https://github.com/krishchow/dji/releases), unzip it, and move **MicButton.app** to Applications before opening it. A release is signed/notarized only when its release notes explicitly say so; CI development artifacts are unsigned.

1. Connect the Mic Mini receiver over USB and link the transmitter to it. Its main connection light should be **solid green**. Blinking green/blue means pairing; hold the receiver’s link button for two seconds to link. The app’s USB status does not establish the transmitter’s radio connection.
2. Open MicButton. Its microphone icon appears in the menu bar.
3. Accept the startup requests for **Input Monitoring** (receiver controls) and **Accessibility** (keyboard output). The Settings buttons let you retry. macOS may require quitting and reopening after permission changes.
4. Click **Record shortcut…**, press the desired shortcut, and release it. Fn is the initial mapping; **Use Fn** restores it. Escape cancels recording.
5. Focus the app you want to control and short-click the transmitter’s link button.

Each click sends a **tap**, not a latched or held key. Configure the destination app’s own shortcut accordingly. MicButton has no dependency on any particular dictation app.

If clicks stop working, open the microphone menu and choose **Reconnect receiver** to refresh the USB connection or **Restart MicButton** to relaunch the app. Restarting keeps your saved shortcut and pause setting.

The power button keeps its normal noise-cancellation behavior. Long presses remain handled by the microphone’s firmware. Mapping pauses while recording a shortcut. If a keyboard modifier is already held, MicButton skips the click to avoid emitting an unintended combination.

“Prevent the receiver’s volume-key action” claims only its HID controls, not USB audio. Uncheck it if another application needs shared access to the controls; clicks may then also raise system volume. Pausing or quitting releases the controls.

## Compatibility and limits

- macOS 13 or later; release builds support Apple silicon and Intel.
- Verified input: DJI USB receiver `2ca3:4011`, reported as `Wireless Mic Rx`.
- Observed link signal: HID report `0x06`, consumer page `0x0c`, Volume Increment usage `0xe9`: value `1` then `0`.
- **Direct Bluetooth mapping is not supported.** Diagnostic tools remain for research and are not bundled in the app.
- Some applications ignore synthetic Fn events. Configure another shortcut in those applications.
- Secure Keyboard Entry, permissions, and the destination app can affect delivery. “Sent” means events were posted, not acknowledged by the destination.
- Hardware capture established receiver event delivery. Automated tests cover filtering and key-sequence construction; test end-to-end behavior with your receiver and target app.

## Build

Install Apple’s Command Line Tools (`xcode-select --install`), then:

```sh
make test
make app                            # current CPU architecture
ARCHS="arm64 x86_64" make app       # universal macOS app
open build/MicButton.app
```

Output: `build/MicButton.app`. The build signs the app with the first **Apple Development** or **Developer ID Application** identity in your keychain, so Input Monitoring and Accessibility grants survive rebuilds. Choose one with `SIGN_IDENTITY="<name or hash>"`; with no identity (or `SIGN_IDENTITY=-`) it falls back to ad-hoc signing, and each rebuild then needs fresh privacy grants. Building does not notarize or apply release hardening; see `docs/releasing.md`.

```sh
python3 scripts/check-public.py     # basic public-file hygiene
make probes                        # optional diagnostics
```

## Source

| Path | Purpose |
| --- | --- |
| `App/` | Native UI, receiver listener, shortcut model, keyboard emitter |
| `Tests/` | Sanitized capture replay, duplicate/reconnect handling, event planning |
| `scripts/` | Reproducible build and basic public-file checks |
| `docs/diagnostics.md` | USB and experimental Bluetooth diagnostics |
| `docs/releasing.md` | Signing, notarization, and release procedure |

Preferences stay locally under `com.absurdism.micbutton`. The app observes only the matched receiver’s HID values. Shortcut recording observes local events while Settings is active; it does not install a global keyboard logger.

## Contributing

Run `make test`, `make app`, and `python3 scripts/check-public.py`. Test disconnect/reconnect, pause/resume, permissions, and output shortcuts on a Mac. CI produces an explicitly unsigned development artifact; signing credentials are never needed for PRs.

Never commit certificates, private keys, signing exports, environment files, or raw capture logs. Use sanitized protocol fixtures. The hygiene script is a guardrail, not a comprehensive secret scanner.

MIT licensed. Independent project; not affiliated with DJI or Apple.
