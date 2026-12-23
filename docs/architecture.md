# Architecture and source map

[Documentation index](README.md) · [Development and verification](development.md)

MacGiver is a single native application with a SwiftUI `MenuBarExtra` window. It has no public HTTP API, standalone CLI, database, or application-level configuration file. Build configuration lives in [project.yml](../project.yml).

## Components and data flow

```mermaid
flowchart TD
    App[MacGiverApp] --> Presentation[AppPresentation]
    Presentation --> UI[MenuBarView]
    Presentation --> Notch[NotchPanel]
    Notch --> UI
    Presentation --> State[AppState]
    Presentation --> Monitor[BatteryMonitor]
    Presentation --> StorageMonitor[StorageMonitor]
    Presentation --> Alerts[SystemAlerts]
    Alerts --> Monitor
    Alerts --> StorageMonitor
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
| [AppPresentation.swift](../Sources/MacGiver/AppPresentation.swift) | Application delegate: owns the shared models, coordinates placement and the Settings window, schedules update checks, and confirms quitting during Homebrew changes. |
| [NotchPanel.swift](../Sources/MacGiver/NotchPanel.swift) | Anchors the AppKit launcher at the hardware notch and keeps its side controls above the expanded dashboard. |
| [NotchView.swift](../Sources/MacGiver/NotchView.swift) | Notch wings, state light, opaque panel surface, and the Now Playing view shared with the dashboard. |
| [MenuBarView.swift](../Sources/MacGiver/MenuBarView.swift) | The panel shared by the menu bar and the notch: overview, `PanelRouter` navigation, and the two-second refresh while visible. |
| [NotchPlayback.swift](../Sources/MacGiver/NotchPlayback.swift) | Routes system media keys and coordinates automatic or manually selected Safari, Apple Music, and Spotify sessions. |
| [NotchMediaDetails.swift](../Sources/MacGiver/NotchMediaDetails.swift) | Queries connected media sources through Apple Events and applies timeline changes to the selected session. |
| [NotchSafariMedia.js](../Resources/NotchSafariMedia.js) | Reads playback metadata from Safari media elements and validates the session before changing playback position. |
| [NotchSystemControls.swift](../Sources/MacGiver/NotchSystemControls.swift) | Reads and writes the notched display brightness through the runtime-loaded DisplayServices framework and exposes both system sliders to the notch UI. |
| [AudioMixer.swift](../Sources/MacGiver/AudioMixer.swift) | Application discovery and process ownership, remembered levels, topology observer, realtime mixdown, and Core Audio taps for adjusted apps only. |
| [AppState.swift](../Sources/MacGiver/AppState.swift) | Keep Awake sessions, keyboard lock with its unlock gesture, backlight state, app status, and the text-extractor shortcut. |
| [GlobalShortcut.swift](../Sources/MacGiver/GlobalShortcut.swift) | Carbon global hot-key registration, shortcut persistence/formatting, and the native settings recorder control. |
| [SettingsView.swift](../Sources/MacGiver/SettingsView.swift) | General, Shortcuts, and Permissions panes. |
| [TextExtractor.swift](../Sources/MacGiver/TextExtractor.swift) | Display capture, selection overlay, Vision OCR in the user's languages, and the result window. |
| [KeyboardBacklight.swift](../Sources/MacGiver/KeyboardBacklight.swift) | Brightness restoration and verified writes through a runtime-loaded CoreBrightness adapter. |
| [BatteryReading.swift](../Sources/MacGiver/BatteryReading.swift) | Hardware reads, battery value decoding, availability states, and bounded chart history. |
| [BatteryMonitor.swift](../Sources/MacGiver/BatteryMonitor.swift) | Sampling every 5 seconds while a panel is visible and every 60 seconds otherwise, wake notifications, and in-memory history. |
| [BatteryMenuPanel.swift](../Sources/MacGiver/BatteryMenuPanel.swift) | Battery summary, metrics, and charts. |
| [StorageReading.swift](../Sources/MacGiver/StorageReading.swift) | Startup-disk capacity, regional byte formatting, and bounded usage history. |
| [StorageMonitor.swift](../Sources/MacGiver/StorageMonitor.swift) | Sampling every 5 seconds while a panel is visible and every 60 seconds otherwise, wake notifications, and in-memory history. |
| [StorageMenuPanel.swift](../Sources/MacGiver/StorageMenuPanel.swift) | Storage summary, capacity metrics, and usage chart. |
| [VolumeMenuPanel.swift](../Sources/MacGiver/VolumeMenuPanel.swift) | Playing and silent applications with volume and mute controls. |
| [HomebrewManager.swift](../Sources/MacGiver/HomebrewManager.swift) | Package inventory, sequential upgrades, uninstall, and `HomebrewCommand`, which runs one cancellable process. |
| [HomebrewMenuPanel.swift](../Sources/MacGiver/HomebrewMenuPanel.swift) | Search, update selection, operation log, Terminal retry, and uninstall confirmation. |
| [GitHubReleaseChecker.swift](../Sources/MacGiver/GitHubReleaseChecker.swift) | Daily and manual checks of the latest GitHub Release, numeric version comparison, and the DMG link. |
| [GitHubUpdatesPanel.swift](../Sources/MacGiver/GitHubUpdatesPanel.swift) | Update status, release notes layout, and the download action. |
| [DesignSystem.swift](../Sources/MacGiver/DesignSystem.swift) | Metrics, the paperclip "M" shape, tiles, rows, notices, page layout, and the panel scroll container. |
| [HistoryChart.swift](../Sources/MacGiver/HistoryChart.swift) | The chart and range picker shared by battery and storage. |
| [Permissions.swift](../Sources/MacGiver/Permissions.swift) | macOS permissions: purpose, status when macOS exposes it, and the System Settings link. |
| [SystemAlerts.swift](../Sources/MacGiver/SystemAlerts.swift) | Optional low-battery and low-storage notifications. |
| [LoginItem.swift](../Sources/MacGiver/LoginItem.swift) | Launch at login through `SMAppService`. |
| [MacGiverIntents.swift](../Sources/MacGiver/MacGiverIntents.swift) | Actions for Shortcuts and Spotlight. |
| [Localizable.xcstrings](../Resources/Localizable.xcstrings) | English source strings, Portuguese and Spanish translations, plural forms, tooltips, and accessibility descriptions. |

## Localization

The app uses native bundle language selection with English as its development language. SwiftUI labels use `LocalizedStringKey`; model and error messages use `String(localized:)`. Battery state identifiers, storage labels, and hardware property names stay independent of translated display text. Numbers use Foundation's regional formatting, preserving the 0–100 percentage scale, signed battery power, and byte units.

App volume uses macOS 14.2+ Core Audio process taps. Only applications that are muted or below full volume are tapped. Their taps, muted when read, feed a private aggregate device whose realtime callback applies each gain and writes to the current output. Unadjusted audio never passes through MacGiver. Levels are saved by bundle identifier. While any level is saved, `CoreAudioTopologyObserver` watches the default output device and process list so taps are rebuilt with no panel open. A helper process is matched to its application by the responsible process, then by bundle identifier. The responsible-process lookup is a private symbol resolved at runtime and is skipped when missing.

Homebrew integration invokes the user's installed `brew` executable with argument arrays rather than a shell. Inventory reads formula and cask lists plus `brew outdated --json=v2`, with standard error kept apart so warnings cannot corrupt the parsed output. Opening the page does not update Homebrew's metadata; the refresh button runs `brew update` first. Upgrades are serialized and stream their output into the UI. Cancelling sends an interrupt, then a termination signal after four seconds. A failed upgrade can be retried in Terminal for installers that require interactive authorization; MacGiver does not escalate privileges or collect credentials. Uninstall uses the package type flag and does not pass `--force`, `--ignore-dependencies`, or cask `--zap`.

The update checker requests the repository's public `releases/latest` API endpoint once a day unless disabled, and on demand. It shows the release notes and opens the release DMG URL for download; the user manually replaces the app from the mounted DMG. This deliberately avoids self-modifying an unsigned installation.

To add or change text, build in Xcode to extract localizable strings, then update all three languages in the string catalog. Xcode compiles it into `.lproj` resources; regenerate the project with XcodeGen after adding resources. `LocalizationTests.swift` checks the compiled tables directly so English fallback cannot hide missing translations.

Run [scripts/test-languages.sh](../scripts/test-languages.sh) to test each language in fresh app processes. `xcodebuild` ignores `-testLanguage` when given an `.xctestrun` file, so the script uses the scheme and a test checks the active language. Inspect compact and expanded layouts, unavailable states, errors, plural counts, tooltips, and VoiceOver labels in each language. Language changes take effect after relaunch.

## Utility state

Keep Awake creates an IOKit `PreventUserIdleSystemSleep` assertion, or `PreventUserIdleDisplaySleep` when the display should stay on. A new assertion is active before the old one is released, and an optional end date stops the session.

Lock Keyboard requires Accessibility trust and installs a session event tap for key, modifier, and media-key events. Mouse events are outside the subscribed mask. Holding both Command keys for three seconds unlocks it. A tap disabled by macOS is enabled again, or the lock ends if Accessibility access is gone. `AppPresentation` releases the lock and the assertion on quit.

Text Extractor captures the display containing the pointer asynchronously with ScreenCaptureKit before presenting a full-screen selection panel. Capture requests use the display ID and native pixel scale; a repeated invocation cancels the previous request and ignores its late result. ScreenCaptureKit handles authorization directly, without a Core Graphics preflight gate. Only an explicit permission-denied capture error prompts the user to check Screen Recording; other capture failures remain retryable errors. The selected rectangle is cropped at the display's backing scale, recognized locally with Vision, and presented in a floating AppKit panel. macOS Screen Recording permission is required because the feature reads pixels from other applications; no screenshot or recognized text is persisted.

The Text Extractor global shortcut uses Carbon's `RegisterEventHotKey`, so it works outside MacGiver without an Accessibility event tap. The default `Command-Shift-7` is loaded from `UserDefaults`; Settings records a physical key code plus modifier mask, attempts registration before saving, and restores the previous registration when the new combination is unavailable.

Backlight state distinguishes **on**, **off**, and **unavailable**. The controller validates finite brightness values in the range `0...1`, saves the latest brightness before turning it off, and uses `0.5` only when no restore value exists. An accepted write is followed by readback attempts for up to approximately 500 ms.

The CoreBrightness adapter validates Objective-C method signatures, finds the built-in keyboard ID, and reads/writes `KeyboardBacklightBrightness`. Private API availability is checked at runtime; unsupported interfaces produce an unavailable state.

## Battery decoding and history

Mac readings combine IOKit power-source descriptions with `AppleSmartBattery` properties. The decoder separates charge state from current direction, handles signed current representations, and derives battery watts from current and voltage.

Health compares available nominal/raw capacity with design capacity. Normalized charge percentages are not used as full-charge capacity. Missing, invalid, or sentinel values remain unavailable.

History retains at most six hours and 4,321 samples. Chart series break after wake notifications, sampling gaps longer than 130 seconds, or missing measurements. Samples are kept only in memory.

## Storage decoding and history

Storage reads use the startup volume's total capacity and its capacity available for important usage, which includes purgeable space. A reading is available only when both values are valid, non-negative, and free space does not exceed total capacity. Used space and percentage are derived from those values; the app does not inspect individual files.

Storage history follows the same six-hour, 4,321-sample in-memory bound as battery history. Its chart breaks after wake notifications, sampling gaps longer than 130 seconds, or unavailable readings.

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
