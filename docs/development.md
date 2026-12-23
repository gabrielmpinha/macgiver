# Development and verification

[Documentation index](README.md) · [Architecture](architecture.md)

## Project setup

Use Xcode 26 or later, Swift 6, and macOS 14.2 Sonoma or later. The deployment target is macOS 14.2. Install [XcodeGen](https://github.com/yonaskolb/XcodeGen) if you need to regenerate the project.

Confirm the selected developer tools:

```bash
xcodebuild -version
xcode-select -p
```

The developer directory must point to a full Xcode installation. If it points to Command Line Tools, select the intended Xcode installation in **Xcode > Settings > Locations > Command Line Tools**.

[project.yml](../project.yml) defines the application and test targets, build settings, sources, resources, and shared scheme. [MacGiver.xcodeproj](../MacGiver.xcodeproj) is the committed generated project.

From the repository root:

```bash
brew install xcodegen
xcodegen generate
open MacGiver.xcodeproj
```

In Xcode, select the **MacGiver** scheme and **My Mac** destination, then run. Regenerate the project after changing its specification or adding/removing source files. Review generated changes alongside the specification.

## Command-line build

```bash
xcodebuild \
  -project MacGiver.xcodeproj \
  -scheme MacGiver \
  -configuration Debug \
  -derivedDataPath /tmp/MacGiverDerivedData \
  build

codesign --verify --deep --strict \
  /tmp/MacGiverDerivedData/Build/Products/Debug/MacGiver.app

open /tmp/MacGiverDerivedData/Build/Products/Debug/MacGiver.app
```

An external DerivedData directory keeps artifacts out of the checkout and avoids signing issues associated with synced-folder metadata. The project also normalizes app-bundle metadata before signing.

A locally built app is not a notarized distribution artifact. Keyboard Light depends on a private framework and is not appropriate for Mac App Store submission.

## DMG release

The repository includes `scripts/create-dmg.sh` for creating a simple unsigned DMG. It packages the Release `.app` with an **Applications** shortcut and does not require an Apple Developer account. It preserves valid app signatures; otherwise, it ad-hoc signs the complete staged app and verifies the bundle before packaging. Ad-hoc signing is not Developer ID signing or notarization, and permissions may need to be granted again after an update. An unsigned download may trigger a Gatekeeper warning on another Mac. For repeatable local permission testing, sign builds with the same Apple Development identity and launch the same installed app path.

GitHub Actions creates a DMG release when a `v*` tag is pushed. For example, after committing a release-ready change:

```bash
git tag vX.Y.Z
git push origin vX.Y.Z
```

The workflow publishes the DMG to a GitHub Release with a description containing only the lines added to `CHANGELOG.md` since the previous version tag. It first checks that the tag matches `APP_VERSION` in `Config/Version.xcconfig` and runs the tests in every language. It fails if no changelog entries were added, so a release cannot silently receive an unrelated or empty description. Developer ID signing and notarization are intentionally outside this simple release path.

## Automated tests

```bash
xcodebuild \
  -project MacGiver.xcodeproj \
  -scheme MacGiver \
  -configuration Debug \
  -derivedDataPath /tmp/MacGiverTestsDerivedData \
  test \
  CODE_SIGNING_ALLOWED=NO
```

Use a separate test DerivedData directory so the unsigned XCTest host does not replace the app used for signed manual validation. Tests disable signing because XCTest adds temporary bundles and frameworks to the host application.

| Test file | Coverage |
| --- | --- |
| [AppStateTests.swift](../Tests/MacGiverTests/AppStateTests.swift) | Keep Awake sessions, the unlock gesture, brightness restoration, failed writes, unsupported keyboards, and retries. |
| [BatteryTests.swift](../Tests/MacGiverTests/BatteryTests.swift) | Apple Silicon/Intel decoding fixtures, charge states, unavailable values, bounded history, and sleep gaps. |
| [StorageTests.swift](../Tests/MacGiverTests/StorageTests.swift) | Capacity decoding, invalid values, byte formatting, bounded history, and sleep gaps. |
| [VolumeTests.swift](../Tests/MacGiverTests/VolumeTests.swift) | Levels, persistence, tapping only adjusted apps, process ownership, and the audio mixdown. |
| [HomebrewTests.swift](../Tests/MacGiverTests/HomebrewTests.swift) | Package decoding, warnings, failures, and cancellation against a fake `brew`. |
| [ServiceTests.swift](../Tests/MacGiverTests/ServiceTests.swift) | Releases, alerts, shortcuts, recognition languages, navigation, and permission links. |
| [NotchTests.swift](../Tests/MacGiverTests/NotchTests.swift) | Notch geometry, transitions, placement, and media sources. |
| [TextExtractorTests.swift](../Tests/MacGiverTests/TextExtractorTests.swift) | Selection geometry, text normalization, and shortcut storage. |
| [LocalizationTests.swift](../Tests/MacGiverTests/LocalizationTests.swift) | Translations, plurals, number formats, and rendered images of every panel. |

Test every language the way CI does, with one build:

```bash
xcodebuild -project MacGiver.xcodeproj -scheme MacGiver -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath /tmp/MacGiverTestsDerivedData \
  build-for-testing CODE_SIGNING_ALLOWED=NO
bash scripts/test-languages.sh /tmp/MacGiverTestsDerivedData
```

Backlight tests inject simulated reads and writes; they do not establish hardware compatibility. Device parser fixtures also do not prove that a particular accessory or OS release publishes the expected values.

## Hardware and UI verification

Use the signed application on real hardware for changes to system integrations or menu behavior.

| Area | Verification |
| --- | --- |
| Menu bar | Open the panel, visit each page, and go back with the chevron, **Esc**, and **Command-[**. Reopen it and confirm it starts at the overview. Check that long pages scroll and the icon follows Keep Awake and Lock Keyboard. |
| Keep Awake | Enable it with and without a time limit and with **Keep the display on too**; use `pmset -g assertions` to check that the assertion appears and is released. |
| Keyboard lock | Grant Accessibility access and enable the lock. Verify that letters, volume, brightness, and media keys are blocked. Unlock once with the pointer and once by holding both Command keys for 3 seconds. Revoke access while locked and confirm the keyboard works. |
| Backlight | Start with visible light, turn it off, and turn it on again. Check the actual keys and restored brightness; also test an initially dark keyboard and external brightness changes while the panel is open. |
| Mac battery | Compare state and available estimates with `pmset -g batt`. Test charging, discharge, unavailable fields, and sleep/wake history gaps. |
| Energy history | Open battery details, confirm the current point appears, wait for another sample, switch between 15m/1h/6h, and verify the chart remains readable across gaps. |
| Mac storage | Compare used and free values with Finder's startup-disk information. Confirm unavailable values render as a clear state if the file-system attributes cannot be read. |
| Storage history | Open storage details, confirm the current usage point appears, wait for another sample, switch between 15m/1h/6h, and verify the chart remains readable across gaps. |
| App volume mixer | Lower one app and verify a second is unaffected. Close the panel, switch output devices, and relaunch the app: its level must hold. Repeat after denying System Audio Recording and confirm the app is still audible. |
| Application refresh | Start and stop audio in an app while the page is open and confirm it moves between **Playing** and **Not playing**. |
| Text extractor | Start from the tile and from the shortcut, select text, and verify **Copy All** and **Capture Again**. Cancel with **Esc**, a right-click, and by closing the window. |
| Homebrew | Update a package, cancel another update, and quit during a third. Confirm the prompt and that `brew` is not left running. |
| Notch | Hover, open the dashboard, visit a page, and press **Esc** twice. Confirm the state light and that text is readable over a bright wallpaper. |
| Settings | Toggle launch at login and alerts, then confirm both in System Settings. |

Record the Mac model, macOS version, device models, and observed results when reporting hardware validation. A successful build, deployment target, or passing fixture test is not evidence of broad hardware compatibility.

## Build troubleshooting

- **Wrong developer directory:** verify `xcode-select -p` and select the full Xcode installation.
- **Missing or outdated generated files:** run `xcodegen generate` from the repository root and inspect the generated diff.
- **Signing rejects resource forks or Finder metadata:** use the external DerivedData path shown above and check that the project's metadata-normalization build phase runs.
- **The app fails signature verification after testing:** rebuild without `CODE_SIGNING_ALLOWED=NO`, using the normal build directory.
- **A system control fails at runtime:** consult [usage troubleshooting](usage.md#troubleshooting) and validate the signed app on the affected hardware.

## Documentation and contributions

Run the relevant verification before committing. Commits use English Conventional Commits with a scope; non-trivial changes include an explanatory body.

When behavior changes, update the matching guide and source-map entry, and append an entry to [CHANGELOG.md](../CHANGELOG.md).

## Branches and pull requests

- Treat `main` as the protected integration branch. Do not develop directly on `main`.
- Create one short-lived branch per focused change from an up-to-date `main`.
- Use descriptive branch names with one of these prefixes: `feat/`, `fix/`, `docs/`, `refactor/`, `test/`, `build/`, or `chore/`.
- Keep each branch limited to one logical outcome; do not mix unrelated cleanup or generated artifacts into the change.
- Open a pull request targeting `main` for every branch, including documentation, build, and repository changes.
- Use a concise Conventional Commit-style pull request title, such as `feat(menu-bar): add utility status summary`.
- Describe the motivation, important implementation details, user-visible impact, and verification performed in the pull request body.
- Do not merge until the `Swift` GitHub Actions workflow passes its build and XCTest jobs and any requested review is resolved.
- Prefer squash merging to keep `main`'s history focused. Delete the branch after merge.
- Create release tags only from `main`; do not publish release artifacts from feature branches.
