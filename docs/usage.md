# Usage and troubleshooting

[Documentation index](README.md) · [Build and verification](development.md)

## Open the panel

Launch MacGiver, then click its menu bar icon. The app runs without a Dock icon.

The panel opens with square battery and storage summaries side by side, an app-volume row, and three utility switches. Battery shows the charge and power state; storage highlights free space and labels its usage bar with the percentage used. Click either tile or anywhere on the app-volume row to open details within the same panel. Use the back chevron to return. Closing and reopening the panel returns it to the compact layout.

The panel fits its content up to the available screen height. Scrolling is available when details, status messages, or a smaller display need more room.

## Use MacGiver at the notch

Open **Settings**, then choose **Placement > Show MacGiver in > Notch**. MacGiver sits at the camera notch on the MacBook display. Move the pointer over the notch to reveal two sliders. Drag the left slider to adjust the current audio output volume, and the right slider to adjust the brightness of the MacBook display. Both stay available while the dashboard is open. A slider is disabled when the device does not support that control.

The lower part of the hover preview shows media controls. **System Media** sends the same play/pause and track keys as the keyboard. Other sources can add artwork, title, and a draggable timeline when that information is available. Choose **Safari** for YouTube and media in the current Safari tab, or choose **Apple Music** or **Spotify**. **Automatic** selects a connected source that is playing.

To show Safari artwork and progress, first enable **Show features for web developers** in **Safari > Settings > Advanced**. In **Safari > Settings > Developer**, turn on **Allow JavaScript from Apple Events**. Select **Safari** in the MacGiver media source menu and click **Connect for artwork and progress** to approve Automation. Approve Accessibility if macOS requests it for system media keys.

Click the center of the notch to open or close the dashboard, or use the grid button in the hover preview to open it. Its overview shows battery and storage summaries, the per-app mixer, Homebrew, Text Extractor, and utility switches. Press **Esc**, click the up chevron, or click outside the app to collapse it. The gear opens **Settings**, where you can switch back to **Menu Bar**.

If the notched display becomes unavailable, MacGiver temporarily uses the menu bar. It returns to the notch when that display is available again. The selected placement is saved across launches.

## Updating MacGiver

Choose **Check for updates** in the menu-bar footer to compare this app with the latest GitHub Release. The panel displays the release notes and offers the official DMG download when a newer version is available. Open the downloaded DMG and drag MacGiver to Applications to replace the installed copy. This is a download-and-install flow, not a silent in-app replacement.

## Homebrew packages

Open **Homebrew** in the menu-bar panel to browse installed formulae and casks. Search by package name or switch to **Updates** to see packages for which Homebrew reports a newer version. Each row shows the installed version and, when available, the current version from Homebrew.

Use the arrow button to update one package, select individual outdated rows and choose **Update selected**, or choose **Update all**. Batch updates run one at a time to avoid competing Homebrew operations. The live, selectable operation log stays above the package list; use **Clear log** to dismiss it. If an installer needs interactive administrator authorization, use **Retry in Terminal** on the failed package so macOS can present the required prompt. MacGiver never collects an administrator password.

Use the minus button and confirm to run `brew uninstall`; Homebrew will keep its normal dependency checks, and cask uninstall does not request the more aggressive `--zap` cleanup. Updating a package may download files, run install scripts, and update Homebrew's local metadata as part of Homebrew's normal behavior. Refreshing the list does not run a package update.

MacGiver finds Homebrew in `/opt/homebrew/bin`, `/usr/local/bin`, or the app's inherited `PATH`. If it is installed elsewhere, make its `bin` directory available on the app's `PATH` and reopen the panel. Package inventory and actions are handled locally by the installed Homebrew command.

## Text Extractor

Click the small **Text Extractor** icon beside **Quick Controls** to begin. MacGiver captures the display under the pointer, dims it, and shows a selection overlay. Drag around the text you want, then release. A small floating window opens with the locally recognized text.

The extracted text is selectable. Use **Copy All** to copy the complete result, or select a smaller part and use the normal macOS copy command. Press **Esc** to cancel an active selection.

The first use requires **System Settings > Privacy & Security > Screen Recording** permission. The selected screenshot and recognized text stay on the Mac; MacGiver has no network backend for this feature. OCR quality depends on the source size, contrast, and legibility. If no text is found, select a larger or sharper area.

The Text Extractor shortcut defaults to **Command-Shift-7**. Open **Settings** from the bottom of the menu-bar panel, or use the standard **Command-,** shortcut, then click the shortcut control and press a new combination. The shortcut must include Command, Control, or Option. If a combination is already registered by macOS or another app, MacGiver keeps the previous working shortcut.

The menu bar symbol changes when Keep Awake or Lock Keyboard is active; the keyboard-lock symbol takes priority when both are enabled.

## Language

MacGiver includes complete English, Portuguese, and Spanish translations. It uses the first supported language in your macOS preferred-language list, falling back to English when none is supported. Regional language preferences such as Portuguese (Brazil), Portuguese (Portugal), and Spanish (Mexico) use the corresponding Portuguese or Spanish translation.

To choose a different language just for MacGiver, open **System Settings > General > Language & Region > Applications** and add MacGiver with your preferred language. Quit and reopen the app after changing it. Numbers and chart times follow your regional formatting preferences, which can differ from the interface language.

The instructions in this guide use the English control names. The app name **MacGiver** remains the same in every language.

## Keep Awake

Enable **Keep Awake** to prevent idle system sleep. Disable it to release the sleep-prevention request. Quitting the app also ends that request.

This feature does not request display-sleep prevention, override an explicit Sleep command, or implement closed-lid operation. It starts disabled when the app launches.

## Lock Keyboard

Enable **Lock Keyboard** before cleaning your keys. On first use:

1. Open **System Settings > Privacy & Security > Accessibility**.
2. Enable MacGiver.
3. Return to MacGiver and enable **Lock Keyboard** again.

The app intercepts key-down, key-up, and modifier-change events in the current user session. The lock is not restricted to the built-in keyboard. Mouse and trackpad input remain available so you can reopen the panel and disable the switch.

This is a cleaning utility, not a security or screen lock. It starts disabled when the app launches.

## Keyboard Light

**Keyboard Light** controls the built-in keyboard backlight:

- Turning it off saves the current brightness for this app session.
- Turning it back on restores that saved value.
- If the keyboard starts dark and there is no saved value, turning it on uses 50% brightness.
- While the panel is open, the switch refreshes once a second to follow external brightness changes.

A change is confirmed by reading brightness back from the hardware. If brightness cannot be read, the switch is disabled and **Retry Keyboard Light** is available. An unconfirmed write displays an error and refreshes the observed state.

The saved brightness is not persisted across launches. Quitting does not explicitly restore brightness. Automatic-brightness and idle-dimming preferences are not changed, although a manual brightness override can take precedence over automatic adjustment.

Backlight control depends on the private CoreBrightness framework. Availability can change with macOS or hardware, and external keyboard lighting is not controlled.

## Mac battery

Expand the battery summary to see:

| Reading | Meaning |
| --- | --- |
| Charge | Current battery percentage. |
| State | On battery, charging, fully charged, or plugged in without charging. |
| Time remaining / Until full | The estimate supplied by macOS; **Estimating…** means no usable estimate is available. |
| Battery power | Watts entering or leaving the battery. Positive means discharge; negative means charging. |
| Health | Estimated capacity relative to the battery's design capacity. |
| Cycles | Reported total battery cycle count. |

Battery power is not total computer or wall-outlet power. A connected charger does not by itself determine whether the battery is charging or discharging.

Health is calculated from available nominal/raw capacity values and may differ from System Settings. Unavailable fields appear as a dash or an unavailable state rather than a fabricated zero.

### Energy history

Select **15m**, **1h**, or **6h** and hover over a chart to inspect a reading.

Mac battery data is sampled every five seconds while the app is running, including when the panel is closed. History begins at launch, retains up to six hours in memory, and is cleared on quit. Sleep/wake transitions, long sampling gaps, and missing measurements break the chart line.

## Permissions and data

Accessibility access is used to intercept keyboard events for Lock Keyboard. The current implementation drops those events rather than recording their contents.

Mac battery readings come from local macOS interfaces. There is no application account, analytics service, or network backend in the current source. Battery history stays in memory; it is not exported or saved between launches.

## Mac storage

The storage summary reports the startup disk exposed by macOS:

| Reading | Meaning |
| --- | --- |
| Used | Space currently occupied on the startup disk. |
| Free space | Space available to store files. |
| Total capacity | The complete capacity reported for the startup disk. |

Values are read from the local file-system attributes for `/`. No files are scanned, opened, uploaded, or modified. If macOS does not provide valid total and free capacities, the panel shows **Storage unavailable** instead of fabricating a percentage.

### Storage history

Select **15m**, **1h**, or **6h** and hover over the chart to inspect a usage reading. Storage data is sampled every five seconds while the app is running, including when the panel is closed. History begins at launch, retains up to six hours in memory, and is cleared on quit. Sleep/wake transitions, long sampling gaps, and missing measurements break the chart line.

## App volume mixer

The **App volume** card controls application audio independently:

- Expand the card to see running applications.
- Drag an app's slider to change only that app's level.
- Use the speaker button to mute or unmute one app.
- Use **Refresh applications** after opening a new audio app or when an app's helper process has just started.

MacGiver uses the macOS 14.2+ Core Audio process-tap API to apply gain while routing tapped audio through a private mixer. Starting the mixer may require **System Settings > Privacy & Security > Screen & System Audio Recording** access. This permission is for app audio capture and does not use the microphone.

The device used to play the final mix remains managed by macOS; MacGiver does not expose an output-device mixer in this panel.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No app window or Dock icon | Open MacGiver from its menu bar icon. This is the intended interface. |
| Lock Keyboard will not enable | Grant Accessibility permission, then try the switch again. If macOS still rejects the event tap, relaunch and retry. |
| Keyboard brightness is unavailable | Confirm the Mac has a built-in backlit keyboard, then click **Retry Keyboard Light**. The private interface may be unavailable on that system. |
| Keep Awake allows the display to turn off | It prevents idle system sleep, not display sleep. |
| Time remaining says **Estimating…** | macOS has not supplied a usable estimate. MacGiver does not invent one. |
| History is empty after launch | Samples accumulate during the current run. The chart shows a point immediately and a line after the next five-second sample; previous sessions are not retained. |
| Storage is unavailable | Check that macOS can report file-system capacity for the startup disk. MacGiver does not scan files or substitute an estimate. |
| App volume is unavailable | Allow MacGiver under **System Audio Recording**, then open the mixer and use **Refresh applications**. A usable macOS output must also be connected. |

For build or signing failures, see [development troubleshooting](development.md#build-troubleshooting).
