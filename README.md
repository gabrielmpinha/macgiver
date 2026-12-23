# MacGiver

> Everyday Mac utilities, one menu bar panel.

MacGiver is a native macOS app for keeping your Mac awake, locking keyboard input while cleaning, extracting text from the screen, controlling the built-in keyboard backlight, mixing application volume, and checking battery and storage information. It lives in the menu bar, with compact summaries that expand into live readings, charts, and utility controls.

## Features

| Feature | What it does |
| --- | --- |
| **Keep Awake** | Prevents idle system sleep, with an optional time limit and the option to keep the display on. |
| **Lock Keyboard** | Blocks every key, including media keys, for cleaning. Unlock with the pointer or by holding both Command keys. |
| **Text Extractor** | Selects an area of the screen, recognizes its text locally, and opens it in a copyable popup. |
| **Keyboard Light** | Turns the built-in backlight off and restores its previous brightness during the same app session. |
| **Mac battery** | Shows charge, charging state, time estimates, battery power, estimated health, and cycle count. |
| **Energy history** | Charts charge and battery power over 15 minutes, 1 hour, or 6 hours. |
| **Mac storage** | Shows used, free, and total space for the startup disk. |
| **Storage history** | Charts startup-disk usage over 15 minutes, 1 hour, or 6 hours. |
| **App volume mixer** | Sets and remembers volume and mute for each application. |
| **Notch mode** | Moves MacGiver to the camera notch, with volume, brightness, and media controls. |
| **Alerts** | Optional notifications for low battery and a nearly full disk. |
| **Shortcuts actions** | Keep Awake, Keyboard Light, and Extract Text in Shortcuts and Spotlight. |
| **Homebrew packages** | Browses installed formulas and apps, updates one, selected, or all outdated packages, and uninstalls individual packages. |
| **GitHub updates** | Checks the latest GitHub Release daily, shows its changelog, and links to the official DMG download. |

Hardware-dependent readings appear only when macOS exposes them. See the [usage guide](docs/usage.md) for support details.

The complete interface is available in **English, Portuguese, and Spanish**, including tooltips, errors, and accessibility descriptions. MacGiver follows the macOS language preference (or the language selected for the app in System Settings), with English as the fallback. Relaunch after changing the language.

## Requirements

- **To run:** macOS 14.2 Sonoma or later. Backlight control requires a supported built-in backlit keyboard.
- **To build:** Xcode 26 or later. The project uses Swift 6 and includes an Icon Composer asset.
- **To regenerate the project:** [XcodeGen](https://github.com/yonaskolb/XcodeGen).

The macOS deployment target is 14.2; this does not guarantee every hardware integration works on every supported release. Keyboard Light uses a private macOS interface that can change between releases.

## Build and launch

With Xcode installed and selected as the active developer directory, run:

```bash
git clone https://github.com/gabrielmpinha/macgiver.git
cd macgiver

# Install XcodeGen with Homebrew if needed.
brew install xcodegen

xcodegen generate
xcodebuild \
  -project MacGiver.xcodeproj \
  -scheme MacGiver \
  -configuration Debug \
  -derivedDataPath /tmp/MacGiverDerivedData \
  build

open /tmp/MacGiverDerivedData/Build/Products/Debug/MacGiver.app
```

Build products go outside the repository to avoid signing problems caused by metadata in synced folders. The generated Xcode project is also committed, so XcodeGen is only necessary when regenerating it.

See the [development guide](docs/development.md) for Xcode setup, testing, and signing checks.

## Build a simple DMG

To create an unsigned DMG for local testing or private sharing:

```bash
xcodebuild \
  -project MacGiver.xcodeproj \
  -scheme MacGiver \
  -configuration Release \
  -destination 'platform=macOS' \
  -derivedDataPath /tmp/MacGiverReleaseDerivedData \
  build \
  CODE_SIGNING_ALLOWED=NO \
  CODE_SIGNING_REQUIRED=NO \
  CODE_SIGN_IDENTITY=""

bash scripts/create-dmg.sh \
  /tmp/MacGiverReleaseDerivedData/Build/Products/Release/MacGiver.app \
  /tmp/MacGiver.dmg
```

The DMG contains `MacGiver.app` and an **Applications** shortcut. Because it is unsigned, macOS may show a Gatekeeper warning when another person opens it. No paid Apple Developer account is needed for this simple package.

Pushing a version tag such as `vX.Y.Z` starts the [DMG release workflow](.github/workflows/release-dmg.yml), which builds the app, creates the DMG, and attaches it to a GitHub Release using GitHub's built-in token. This workflow does not sign or notarize the app.

## Usage

1. Launch MacGiver and click the paperclip "M" in the menu bar. There is no Dock icon.
2. Click a control tile: **Keep Awake**, **Lock Keyboard**, **Keyboard Light**, or **Extract Text**.
3. Click **Battery** or **Storage** for details and history.
4. Open **App volume** or **Homebrew** from the list below them.
5. Use the **…** menu for updates, Settings, Help, and Quit.

**Lock Keyboard** requires permission in **System Settings > Privacy & Security > Accessibility**. After enabling MacGiver there, return to the panel and try the switch again. Turn the lock off with the pointer, or hold both Command keys for 3 seconds.

**Text Extractor** requires **System Settings > Privacy & Security > Screen Recording** permission. MacGiver captures the selected display locally, sends the selected image to Apple's Vision text recognizer, and does not upload the screenshot or recognized text. Press **Esc** while selecting to cancel.

The Text Extractor shortcut defaults to **Command-Shift-7**. Open **Settings** or press **Command-,** to record a different shortcut. The shortcut must include Command, Control, or Option; if macOS or another app already owns the combination, MacGiver keeps the previous shortcut and reports the conflict.

Keep Awake lets the display turn off unless you choose to keep it on, and it does not provide a closed-lid mode. Battery power is the flow into or out of the battery, not total Mac or wall-outlet consumption.

Storage usage reports the startup disk's used, free, and total capacity from macOS. Its history is sampled while MacGiver is running and is kept only for the current session.

For brightness behavior and common problems, see the [usage and troubleshooting guide](docs/usage.md).

## Testing

```bash
xcodebuild \
  -project MacGiver.xcodeproj \
  -scheme MacGiver \
  -configuration Debug \
  -derivedDataPath /tmp/MacGiverTestsDerivedData \
  test \
  CODE_SIGNING_ALLOWED=NO
```

Tests cover the utilities, battery and storage decoding, audio mixing, Homebrew commands, alerts, navigation, and complete translations. System integrations use simulated providers in unit tests; real audio changes and menu bar interaction require the [manual verification steps](docs/development.md#hardware-and-ui-verification).

## Tech stack

| Technology | Role |
| --- | --- |
| Swift 6 | Application code and concurrency |
| SwiftUI and AppKit | Menu bar UI, application lifecycle, and wake notifications |
| Swift Charts | Interactive battery and storage history |
| Homebrew CLI | Local package inventory, updates, and uninstall actions |
| Xcode String Catalogs | English, Portuguese, and Spanish localization with native language selection |
| IOKit | Sleep prevention and Mac power-source data |
| Core Graphics and Accessibility | Keyboard event interception and permission checks |
| App Intents, UserNotifications, and ServiceManagement | Shortcuts actions, alerts, and launch at login |
| Vision | Local OCR for the Text Extractor |
| CoreAudio | Process taps, per-application gain/mute, and private aggregate-device rendering |
| CoreBrightness (private, loaded at runtime) | Built-in keyboard backlight control |
| XcodeGen and XCTest | Project generation and automated tests |

## Documentation

- [Documentation index](docs/README.md) — find the guide for your task.
- [Usage and troubleshooting](docs/usage.md) — controls, permissions, battery readings, and common problems.
- [Development and verification](docs/development.md) — build, test, and validate changes.
- [Architecture and source map](docs/architecture.md) — components, data flow, and integration limits.
- [Changelog](CHANGELOG.md) — documented changes.

## License

[MIT](LICENSE) © 2026 Gabriel Pinheiro.
