# Architecture and source map

[Documentation index](README.md) · [Development and verification](development.md)

MacGiver is a single native application with a SwiftUI `MenuBarExtra` window. It has no public HTTP API, standalone CLI, database, or application-level configuration file. Build configuration lives in [project.yml](../project.yml).

## Components and data flow

```mermaid
flowchart TD
    App[MacGiverApp] --> UI[MenuBarView]
    App --> State[AppState]
    App --> Monitor[BatteryMonitor]
    App --> StorageMonitor[StorageMonitor]
    UI --> State
    State --> Extractor[Text extractor]
    UI --> AudioMixer
    UI --> Panel[BatteryMenuPanel]
    UI --> StoragePanel[StorageMenuPanel]
    UI --> BrewPanel[HomebrewMenuPanel]
    BrewPanel --> BrewManager[HomebrewManager]
    UI --> ReleasePanel[GitHubUpdatesPanel]
    ReleasePanel --> ReleaseChecker[GitHubReleaseChecker]
    ReleaseChecker --> ReleasesAPI[GitHub Releases API]
    Panel --> Monitor
    StoragePanel --> StorageMonitor
    State --> Sleep[IOKit sleep assertion]
    State --> Lock[Core Graphics event tap]
    State --> Light[KeyboardBacklightController]
    Light --> CB[Private CoreBrightness framework]
    Monitor --> Mac[BatteryHardware and BatteryHistory]
    StorageMonitor --> Storage[StorageHardware and StorageHistory]
    AudioMixer --> CoreAudio[CoreAudio process taps]
    BrewManager --> Brew[Installed Homebrew command]
    Mac --> IOKit[IOKit power sources and IORegistry]
    Storage --> FileSystem[Startup volume file-system attributes]
    Extractor --> Capture[ScreenCaptureKit display capture]
    Extractor --> Vision[Vision OCR]
```

| Source | Responsibility |
| --- | --- |
| [MacGiverApp.swift](../Sources/MacGiver/MacGiverApp.swift) | Declares the menu bar scene and app commands. |
| [AppPresentation.swift](../Sources/MacGiver/AppPresentation.swift) | Owns shared utility models and coordinates the saved placement, display fallback, and Settings window. |
| [NotchPanel.swift](../Sources/MacGiver/NotchPanel.swift) | Anchors the AppKit launcher at the hardware notch and keeps its side controls above the expanded dashboard. |
| [NotchView.swift](../Sources/MacGiver/NotchView.swift) | SwiftUI notch controls, live battery and storage summaries, and dashboard shortcuts. |
| [MenuBarView.swift](../Sources/MacGiver/MenuBarView.swift) | Utility switches, compact/expanded presentation, one-second visible-panel brightness/audio refresh, and quit action. |
| [NotchPlayback.swift](../Sources/MacGiver/NotchPlayback.swift) | Routes system media keys and coordinates automatic or manually selected Safari, Apple Music, and Spotify sessions. |
| [NotchMediaDetails.swift](../Sources/MacGiver/NotchMediaDetails.swift) | Queries connected media sources through Apple Events and applies timeline changes to the selected session. |
| [NotchSafariMedia.js](../Resources/NotchSafariMedia.js) | Reads playback metadata from Safari media elements and validates the session before changing playback position. |
| [NotchSystemControls.swift](../Sources/MacGiver/NotchSystemControls.swift) | Reads and writes the notched display brightness through the runtime-loaded DisplayServices framework and exposes both system sliders to the notch UI. |
| [AudioMixer.swift](../Sources/MacGiver/AudioMixer.swift) | Running-application discovery, per-app volume state, Core Audio process taps, private aggregate rendering, and injectable provider/engine boundaries. |
| [AppState.swift](../Sources/MacGiver/AppState.swift) | Main-actor published utility state, menu symbol, idle-sleep assertion, keyboard event tap, backlight errors, text-extractor launch action, and persisted shortcut registration. |
| [GlobalShortcut.swift](../Sources/MacGiver/GlobalShortcut.swift) | Carbon global hot-key registration, shortcut persistence/formatting, and the native settings recorder control. |
| [SettingsView.swift](../Sources/MacGiver/SettingsView.swift) | Native settings form for app placement and the Text Extractor shortcut. |
| [TextExtractor.swift](../Sources/MacGiver/TextExtractor.swift) | Display capture, drag-selection overlay, Vision OCR, copyable result panel, and Screen Recording permission guidance. |
| [KeyboardBacklight.swift](../Sources/MacGiver/KeyboardBacklight.swift) | Brightness restoration and verified writes through a runtime-loaded CoreBrightness adapter. |
| [BatteryReading.swift](../Sources/MacGiver/BatteryReading.swift) | Hardware reads, battery value decoding, availability states, and bounded chart history. |
| [BatteryMonitor.swift](../Sources/MacGiver/BatteryMonitor.swift) | Five-second sampling, wake notifications, and in-memory history. |
| [BatteryMenuPanel.swift](../Sources/MacGiver/BatteryMenuPanel.swift) | Battery summary, metrics, and charts. |
| [StorageReading.swift](../Sources/MacGiver/StorageReading.swift) | Startup-disk capacity decoding, regional byte formatting, and bounded usage history. |
| [StorageMonitor.swift](../Sources/MacGiver/StorageMonitor.swift) | Five-second storage sampling, wake notifications, and in-memory history. |
| [StorageMenuPanel.swift](../Sources/MacGiver/StorageMenuPanel.swift) | Storage summary, capacity metrics, and usage chart. |
| [VolumeMenuPanel.swift](../Sources/MacGiver/VolumeMenuPanel.swift) | Compact app-volume summary, per-application rows, mute controls, permission states, and refresh action. |
| [HomebrewManager.swift](../Sources/MacGiver/HomebrewManager.swift) | Discovers Homebrew, reads installed formula and cask versions, identifies outdated packages, streams command output, and runs sequential upgrade batches or uninstall commands. |
| [HomebrewMenuPanel.swift](../Sources/MacGiver/HomebrewMenuPanel.swift) | Homebrew package counts, search/filter, version rows, update selection, live operation log, Terminal retry, and uninstall confirmation. |
| [GitHubReleaseChecker.swift](../Sources/MacGiver/GitHubReleaseChecker.swift) | Reads the latest public GitHub Release, compares semantic version components, and opens its DMG or release page. |
| [GitHubUpdatesPanel.swift](../Sources/MacGiver/GitHubUpdatesPanel.swift) | Displays the installed/latest version, release notes, update status, and official download action. |
| [Localizable.xcstrings](../Resources/Localizable.xcstrings) | English source strings, Portuguese and Spanish translations, plural forms, tooltips, and accessibility descriptions. |

## Localization

The app uses native bundle language selection with English as its development language. SwiftUI labels use `LocalizedStringKey`; model and error messages use `String(localized:)`. Battery state identifiers, storage labels, and hardware property names stay independent of translated display text. Numbers use Foundation's regional formatting, preserving the 0–100 percentage scale, signed battery power, and byte units.

App volume control uses macOS 14.2+ Core Audio process taps. Each active process is tapped with muted-when-read behavior, then a private aggregate device feeds a realtime render callback that applies the per-app gain before sending the mixed stream to the current system output. The UI stores the desired level by application process ID while the process remains available; helper processes are attributed by bundle-ID prefix. The system output device is an engine clock source only and is not part of the user-facing mixer model.

Homebrew integration invokes the user's installed `brew` executable with argument arrays rather than a shell. Inventory reads formula and cask lists plus `brew outdated --json=v2`; refresh disables Homebrew's automatic metadata update, while an explicit package upgrade retains Homebrew's default update behavior. Upgrades are serialized and stream combined stdout/stderr into the UI. A failed upgrade can be retried in Terminal for installers that require interactive authorization; MacGiver does not escalate privileges or collect credentials. Uninstall uses the package type flag and does not pass `--force`, `--ignore-dependencies`, or cask `--zap`.

The update checker requests the repository's public `releases/latest` API endpoint. It shows the release notes and opens the release DMG URL for download; the user manually replaces the app from the mounted DMG. This deliberately avoids self-modifying an unsigned installation.

To add or change text, build in Xcode to extract localizable strings, then update all three languages in the string catalog. Xcode compiles it into `.lproj` resources; regenerate the project with XcodeGen after adding resources. `LocalizationTests.swift` checks the compiled tables directly so English fallback cannot hide missing translations.

Run the test suite with `-testLanguage en -testRegion US`, `-testLanguage pt -testRegion BR`, and `-testLanguage es -testRegion ES` to exercise native language selection in fresh app processes. Inspect compact and expanded layouts, unavailable states, errors, plural counts, tooltips, and VoiceOver labels in each language. Language changes take effect after relaunch.

## Utility state

Keep Awake creates an IOKit `PreventUserIdleSystemSleep` assertion and releases it on disable or cleanup. It does not create a display-sleep assertion.

Lock Keyboard requires Accessibility trust and installs a session event tap for key-down, key-up, and modifier-change events. Mouse events are outside the subscribed mask. A disabled event tap is re-enabled when macOS reports a timeout or user-input disable event.

Text Extractor captures the display containing the pointer asynchronously with ScreenCaptureKit before presenting a full-screen selection panel. Capture requests use the display ID and native pixel scale; a repeated invocation cancels the previous request and ignores its late result. ScreenCaptureKit handles authorization directly, without a Core Graphics preflight gate. Only an explicit permission-denied capture error prompts the user to check Screen Recording; other capture failures remain retryable errors. The selected rectangle is cropped at the display's backing scale, recognized locally with Vision, and presented in a floating AppKit panel. macOS Screen Recording permission is required because the feature reads pixels from other applications; no screenshot or recognized text is persisted.

The Text Extractor global shortcut uses Carbon's `RegisterEventHotKey`, so it works outside MacGiver without an Accessibility event tap. The default `Command-Shift-7` is loaded from `UserDefaults`; Settings records a physical key code plus modifier mask, attempts registration before saving, and restores the previous registration when the new combination is unavailable.

Backlight state distinguishes **on**, **off**, and **unavailable**. The controller validates finite brightness values in the range `0...1`, saves the latest brightness before turning it off, and uses `0.5` only when no restore value exists. An accepted write is followed by readback attempts for up to approximately 500 ms.

The CoreBrightness adapter validates Objective-C method signatures, finds the built-in keyboard ID, and reads/writes `KeyboardBacklightBrightness`. Private API availability is checked at runtime; unsupported interfaces produce an unavailable state.

## Battery decoding and history

Mac readings combine IOKit power-source descriptions with `AppleSmartBattery` properties. The decoder separates charge state from current direction, handles signed current representations, and derives battery watts from current and voltage.

Health compares available nominal/raw capacity with design capacity. Normalized charge percentages are not used as full-charge capacity. Missing, invalid, or sentinel values remain unavailable.

History retains at most six hours and 4,321 samples. Chart series break after wake notifications, sampling gaps longer than 20 seconds, or missing measurements. Samples are kept only in memory.

## Storage decoding and history

Storage reads use `FileManager` file-system attributes for `/`, specifically the system-reported total and free byte counts. A reading is available only when both values are valid, non-negative, and free space does not exceed total capacity. Used space and percentage are derived from those values; the app does not inspect individual files.

Storage history follows the same six-hour, 4,321-sample in-memory bound as battery history. Its chart breaks after wake notifications, sampling gaps longer than 20 seconds, or unavailable readings.

## Repository layout

```text
MacGiver.xcodeproj/       Generated Xcode project and shared scheme
Sources/MacGiver/         Application and system integrations
Tests/MacGiverTests/      XCTest suites
Resources/               Application resources
docs/                    Usage, development, and architecture guides
project.yml              XcodeGen specification
CHANGELOG.md             Documented change history
LICENSE                  MIT license
```

There are no additional package dependencies for the main app.
