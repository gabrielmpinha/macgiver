# Changelog

This file records documented changes from its introduction onward; it does not reconstruct earlier release history.

## 2026-12-23 — Load app icons in the background

- App volume loads application icons away from the main thread, so a slow macOS icon service no longer freezes the panel. On the GitHub runners this made one test take up to 80 minutes.
- CI jobs stop after 20 minutes and releases after 30.
- Verification: all tests passed locally in the three languages, and the rendered App volume panel shows its icons.

## 2026-12-23 — Run CI on Intel runners

- CI and releases use `macos-26-intel`, because jobs on `macos-latest` were cancelled after 15 minutes without a machine. Both have Xcode 26.6.
- Releases check that the app contains both Apple silicon and Intel code.
- Verification: locally, the architecture check accepted a universal Release build and rejected an arm64-only copy.

## 2026-12-23 — Build with Xcode 26.6

- Fixed a build failure with Xcode 26.6, which the GitHub runners use: its Swift compiler crashes when a binding receives a function directly, so those bindings now use closures. Also declared a closure result type that it could not infer.
- Verification: all tests passed locally in the three languages with Xcode 27.3.

## 2026-12-23 — Version 0.2.0

- Set the app version to 0.2.0 for the release with notch mode and the redesigned app.
- Verification: the Release build, DMG packaging, and generated release notes were checked locally.

## 2026-12-23 — Test every language in CI

- CI builds once and runs the tests in English, Portuguese, and Spanish, checking that each language is really active.
- Releases run the same tests, require the tag to match `APP_VERSION`, and use the workflow run as the build number.
- Verification: `scripts/test-languages.sh` passed locally in all three languages; the workflows have not run on GitHub yet.

## 2026-12-23 — Redesigned app

### Interface

- Rebuilt the panel as one overview shared by the menu bar and the notch, with control tiles, battery and storage tiles, and tools. Details open as animated pages that honor Reduce Motion, with keyboard shortcuts for back, refresh, search, Settings, and Quit.
- Replaced the menu bar bolt with the paperclip "M"; it becomes a cup or a lock while Keep Awake or Lock Keyboard is on.
- Made the notch panel opaque so text stays readable over any background, added media controls to the dashboard, and added a state light.
- Split Settings into General, Shortcuts, and Permissions.

### Added

- Keep Awake time limits and an option to keep the display on.
- Launch at login, optional battery and storage alerts, a permissions page, a daily update check that can be turned off, and actions for Shortcuts and Spotlight.
- App volume levels are remembered for each app.
- Lock Keyboard can be released by holding both Command keys for 3 seconds.

### Changed and fixed

- App volume processes audio only from apps that are muted or below 100%, instead of every app, and follows output device changes with the panel closed. Audio from browser helper processes is matched to its browser.
- Lock Keyboard also blocks media keys, and unlocks if Accessibility access is lost.
- Homebrew warnings no longer break the package list, cancelling is safe at any moment, pinned formulae are respected, the refresh button downloads the latest index, and quitting during a change asks first.
- Text Extractor recognizes text in the user's languages, leaves MacGiver out of the capture, and can be cancelled with a right-click.
- Free space includes what macOS can purge. Readings are taken once a minute instead of every five seconds while no panel is open.
- A Mac without a backlit keyboard no longer shows an error.

Verification: 90 XCTest cases passed in each of English, Portuguese, and Spanish; the signed Debug build passed strict signature verification and launched. Panels were inspected as rendered images. Audio routing, the keyboard lock, Homebrew changes, and the notch were not exercised on hardware.

## 2026-12-23 — New app icon

- Replaced the battery-and-pliers icon with a single paperclip bent into an "M", layered for Icon Composer so the default, dark, and tinted appearances all render from one shape.
- Verification: rendered with Icon Composer's `ictool` in default, dark, and tinted appearances, and at 16 points.

## 2026-12-23 — Notch mode

- Added an optional capsule at the MacBook camera notch with battery charge, utility status, and an expandable dashboard.
- Refined the notch idle state and moved the hover preview to the sides of the camera cutout. The dashboard now opens from the lower edge of the cutout.
- Smoothed the hover, open, and close transitions and measured the dashboard before opening.
- Added system-output volume and MacBook screen brightness sliders to the notch. Both sliders stay visible when the dashboard opens.
- Added system media controls below the notch sliders on hover, with artwork and seeking for connected Safari, Apple Music, and Spotify sessions.
- Restyled the notch with a black-to-transparent fade, Liquid Glass controls, and an explicit dashboard button in the hover preview.
- Added a persistent placement setting with automatic menu bar fallback when the notched display is unavailable.
- Added English, Portuguese, and Spanish labels for the new interface.

## 2026-10-11 — Homebrew package manager

- Added a menu-bar panel for installed formulae and casks with package search, installed/latest versions, and an updates-only filter.
- Added per-package, selected-package, and update-all actions. Batch upgrades run sequentially to avoid overlapping Homebrew operations.
- Stream Homebrew output in a selectable log panel, and offer a Terminal retry after failures for installers that may need interactive administrator authorization (such as `.pkg` casks).
- Added a GitHub Releases check that displays the latest version and release notes, with a direct download of the official DMG.
- Kept confirmed uninstall behavior; Homebrew's normal dependency checks and cask uninstall behavior are preserved.
- Added English, Portuguese, and Spanish strings and documented package discovery and command behavior.
- Verification: XcodeGen project generation and Debug build; automated tests and live menu interaction were not run.

## 2026-09-23 — Text extractor permission recovery

- Capture through ScreenCaptureKit instead of blocking on a Core Graphics permission preflight result, and show permission guidance only when capture actually reports access denied.
- Preserve display pixel resolution and ignore late capture results or errors after another extraction starts.
- Seal and verify unsigned app bundles during DMG packaging while preserving valid developer signatures.
- Verification: 54 XCTest cases passed, followed by all 11 Text Extractor tests after a cancellation refinement; Apple Development-signed Release build and strict installed-bundle verification passed. Both developer-signed and unsigned-input DMGs were created, mounted, and signature-verified. Installed-app selection/OCR still needs live confirmation; menu-bar automation timed out.

## 2026-09-18 — Configurable text extractor shortcut

- Added a native global shortcut for Text Extractor, defaulting to Command-Shift-7 after checking the current macOS screenshot and symbolic shortcut configuration.
- Added a native Settings window and menu-bar Settings button where users can record, reset, and persist a different shortcut.
- Preserve the previous working registration when a chosen combination is unavailable, require a Command, Control, or Option modifier, and document the shortcut behavior in English, Portuguese, and Spanish.
- Verification: XcodeGen regeneration; 49 XCTest cases passed in English/US, Portuguese/Brazil, and Spanish/Spain; live interaction remains unverified because the macOS session is locked.

## 2026-09-18 — Screen text extractor

- Added a menu-bar Text Extractor action with a full-screen drag-selection overlay.
- Capture the selected display area locally, recognize text with Vision, and show the result in a small floating, selectable popup with a Copy All action.
- Added Screen Recording permission guidance, localized English/Portuguese/Spanish UI strings, geometry/OCR normalization tests, and usage/development/architecture documentation.
- Verification: XcodeGen regeneration and 46 XCTest cases passed with code signing disabled; signed manual UI verification remains to be completed on an unlocked desktop with Screen Recording permission available.

## 2026-09-17 — Application icons in the volume mixer

- Show each application's native icon in the volume mixer, resolving the running instance first and its installed bundle as a fallback.
- Keep the application icon visible while muted, and use a generic app symbol only when no icon can be resolved.
- Verification: five mixer tests and the localized panel-rendering test passed; inspected the Music icon in the rendered mixer; signed Debug build and strict code-signature verification passed.

## 2026-09-17 — Compact menu overview

- Placed battery and storage in matching 170-point square tiles side by side, keeping the quick controls and footer visible in the normal overview.
- Let the panel fit its content within the opening display's available height, with scrolling for longer details or error messages.
- Made the entire app-volume row clickable and added hover/pressed feedback to the summary buttons.
- Clarified free versus used storage and unavailable battery/storage states, with English, Portuguese, and Spanish labels.
- Verification: 43 XCTest cases passed in each supported language; localized light/dark and unavailable-state renders inspected; compact height and constrained-scroll fixtures passed; signed Debug build and strict code-signature verification passed. Live menu interaction remains unverified because macOS was locked during UI validation.

## 2026-09-17 — Per-application volume mixer

- Replaced the output-device volume panel with independent sliders and mute controls for running applications.
- Added a macOS 14.2+ Core Audio process-tap engine that applies per-app gain through a private aggregate render path, including helper-process attribution and permission guidance.
- Updated English, Portuguese, and Spanish strings, simulated provider/engine tests, app-volume usage and architecture documentation, and manual permission/audio verification steps.
- Verification: XcodeGen regeneration; English, Portuguese, and Spanish XCTest suites; signed Debug build; strict bundle code-sign verification.

## 2026-09-16 — Storage usage monitoring

- Added a compact startup-disk storage summary alongside the battery summary in the menu-bar panel.
- Added expanded storage details for used, free, and total capacity, plus interactive 15-minute, 1-hour, and 6-hour usage history.
- Added local file-system capacity reading, unavailable-value handling, English/Portuguese/Spanish strings, and deterministic storage history tests.
- Verification: XcodeGen regeneration; 38 XCTest cases passed in English, Portuguese, and Spanish with code signing disabled; signed Debug build and strict codesign verification; hosted compact, battery-detail, and storage-detail fixtures rendered.

## 2026-09-16 — Changelog-based release notes

- Generate GitHub Release descriptions from only the `CHANGELOG.md` lines added since the previous version tag.
- Fail the release workflow when no new changelog entries are available instead of publishing an unrelated or empty description.
- Verification: generated notes from the `v0.1.0` to current `CHANGELOG.md` diff and confirmed the output contains only newly added entries.

## 2026-09-16 — English, Portuguese, and Spanish localization

- Added a native String Catalog covering the complete interface, battery states, utility errors, tooltips, chart labels, and accessibility descriptions in English, Portuguese, and Spanish.
- Follow macOS language preferences and per-app language selection, including regional variants, with English fallback after relaunch. Preserve regional number formatting and plural forms.
- Allow longer utility descriptions to wrap and move the history range picker below its title so translated labels fit inside the menu panel.
- Added compiled-resource completeness checks, runtime localization tests, and deterministic AppKit-hosted view fixtures using an injectable battery reader.
- Verification: signed Debug build and strict code-signature validation; 33 XCTest cases passed for each of English/US, Portuguese/Brazil, and Spanish/Spain; 8 localization cases passed with French/France preferences and English fallback. Audited all 74 extracted catalog keys and inspected hosted-view renders for all three languages. Live menu interaction remains unverified because UI automation timed out.

## 2026-09-16 — Branch and pull request policy

- Documented the protected-`main` branch workflow, branch naming conventions, pull request requirements, CI gate, merge preference, and release boundary in `docs/development.md`.
- Verification: confirmed the policy matches the current `Swift` pull request workflow and tag-based DMG release workflow.

## 2026-09-16 — DMG release automation

- Replaced the Swift Package CI template with Xcode project build and test commands.
- Added a simple unsigned DMG packaging script and a tag-triggered GitHub Release workflow.
- Documented local DMG creation and the expected Gatekeeper warning for unsigned distribution.
- Verification: local Release build and DMG creation completed successfully; existing tests remain covered by the Xcode CI workflow.

## 2026-09-16 — Battery history cleanup

- Removed connected-device battery discovery and its optional iPhone/iPad helper from the battery panel.
- Fixed the energy-history charts so the selected time window remains stable and isolated readings remain visible while the next samples are collected.
- Verification: battery and app-state XCTest suites pass after removing device-only coverage.

## 2026-09-16 — Menu bar interface refresh

- Reworked the menu bar panel into a compact utility cockpit with a clearer header, active utility count, and native macOS material styling.
- Added distinct visual states for Keep Awake, Lock Keyboard, and Keyboard Light, including clearer unavailable and recovery states.
- Refined the battery summary and expanded battery details flow with live status, refresh controls, and more consistent cards.
- Verification: Debug build succeeded and all 30 XCTest cases passed with `CODE_SIGNING_ALLOWED=NO`.

## 2026-09-16 — Documentation refresh

- Reworked the English README around current features, requirements, build/launch commands, and daily use.
- Added usage and troubleshooting, development and verification, and architecture guides so users and contributors can find the appropriate level of detail.
- Clarified idle-sleep behavior, battery power semantics, session-only history, optional iOS helpers, and hardware-validation limits.
- Verification: reviewed behavior against source, project configuration, and test coverage; checked documentation links and command examples.
- Compatibility: documentation-only change; application behavior and configuration are unchanged.
