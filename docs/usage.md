# Usage and troubleshooting

[Documentation index](README.md) · [Build and verification](development.md)

## Open the panel

Launch MacGiver, then click the paperclip "M" in the menu bar. The app runs without a Dock icon.

The overview has three parts:

- **Controls:** Keep Awake, Lock Keyboard, Keyboard Light, and Extract Text. Click a tile to use it.
- **Status:** battery and storage. Click a tile for its details and history.
- **Tools:** App volume and Homebrew.

Details open in the same panel. Go back with the chevron, **Esc**, or **Command-[**. **Command-R** refreshes the current page. Closing the panel returns it to the overview.

The **…** menu holds updates, Settings (**Command-,**), About, Help, and Quit (**Command-Q**). The panel fits its content and scrolls only when the display is too short.

The menu bar icon becomes a cup while Keep Awake is on and a lock while the keyboard is locked. The lock takes priority.

## Use MacGiver at the notch

Open **Settings > General**, then choose **Show MacGiver in > Notch**. MacGiver sits at the camera notch on the MacBook display. Move the pointer over the notch to reveal two sliders. Drag the left slider to adjust the current audio output volume, and the right slider to adjust the brightness of the MacBook display. Both stay available while the dashboard is open. A slider is disabled when the device does not support that control.

The lower part of the hover preview shows media controls. **System Media** sends the same play/pause and track keys as the keyboard. Other sources can add artwork, title, and a draggable timeline when that information is available. Choose **Safari** for YouTube and media in the current Safari tab, or choose **Apple Music** or **Spotify**. **Automatic** selects a connected source that is playing.

To show Safari artwork and progress, first enable **Show features for web developers** in **Safari > Settings > Advanced**. In **Safari > Settings > Developer**, turn on **Allow JavaScript from Apple Events**. Select **Safari** in the MacGiver media source menu and click **Connect for artwork and progress** to approve Automation. Approve Accessibility if macOS requests it for system media keys.

Click the center of the notch to open or close the dashboard, or use the grid button in the hover preview to open it. The dashboard is the same panel as in the menu bar, with the media controls added at the top. **Esc** goes back one page, then closes the dashboard. The up chevron or a click outside the app also closes it. **… > Settings** lets you switch back to **Menu Bar**.

A small light under the notch is orange while Keep Awake is on and red while the keyboard is locked.

If the notched display becomes unavailable, MacGiver temporarily uses the menu bar. It returns to the notch when that display is available again. The selected placement is saved across launches.

## Updating MacGiver

MacGiver asks GitHub for the latest release once a day and shows **Update available** in the panel when there is one. Turn this off in **Settings > General**. Choose **… > Check for updates** to check at any time. The panel displays the release notes and offers the official DMG download when a newer version is available. Open the downloaded DMG and drag MacGiver to Applications to replace the installed copy. This is a download-and-install flow, not a silent in-app replacement.

## Homebrew packages

Open **Homebrew** to browse installed formulae and casks. Search by name (**Command-F**) or switch to **Updates**. Each row shows the installed version and, when there is one, the newer version. A pin marks formulae you pinned in Homebrew; those are never updated.

Opening the page lists what Homebrew already knows. The refresh button also downloads the latest package index, which takes longer.

Use **Update** on a row, select several rows, or choose **Update all**. Updates run one at a time. The log opens while Homebrew works, and the cancel button interrupts the current command. If an installer needs administrator interaction, **Retry in Terminal** lists each package that failed. MacGiver never collects an administrator password.

To uninstall, open a row's **…** menu, choose **Uninstall…**, and confirm. Homebrew keeps its normal dependency checks, and cask uninstall does not request the more aggressive `--zap` cleanup.

If you quit while Homebrew is changing packages, MacGiver asks first, because stopping can leave a package half installed.

MacGiver finds Homebrew in `/opt/homebrew/bin`, `/usr/local/bin`, or the app's inherited `PATH`.

## Text Extractor

Click **Extract Text**, or press **Command-Shift-7** in any app. MacGiver captures the display under the pointer and dims it. Drag around the text you want. A small window opens with the recognized text.

Select part of the text, or use **Copy All**. **Capture Again** starts a new selection. Press **Esc** or right-click to cancel a selection.

Text is recognized in your preferred macOS languages, with automatic language detection. Quality depends on the size, contrast, and legibility of the source. If no text is found, select a larger or sharper area.

The first use requires Screen Recording permission. The screenshot and the text stay on the Mac.

Change the shortcut in **Settings > Shortcuts**. It must include Command, Control, or Option. If macOS or another app already uses a combination, MacGiver keeps the previous one.

## Shortcuts app

The Shortcuts app and Spotlight can run **Set Keep Awake** (with an optional number of minutes), **Set Keyboard Light**, and **Extract Text from Screen**.

## Language

MacGiver includes complete English, Portuguese, and Spanish translations. It uses the first supported language in your macOS preferred-language list, falling back to English when none is supported. Regional language preferences such as Portuguese (Brazil), Portuguese (Portugal), and Spanish (Mexico) use the corresponding Portuguese or Spanish translation.

To choose a different language just for MacGiver, open **System Settings > General > Language & Region > Applications** and add MacGiver with your preferred language. Quit and reopen the app after changing it. Numbers and chart times follow your regional formatting preferences, which can differ from the interface language.

The instructions in this guide use the English control names. The app name **MacGiver** remains the same in every language.

## Keep Awake

Click **Keep Awake** to prevent idle system sleep, and click again to stop. The timer button on the tile sets a limit of 30 minutes, 1 hour, or 2 hours. The tile shows when it will end.

The display can still turn off unless **Keep the display on too** is selected, in the timer menu or in **Settings > General**. That choice is remembered.

Keep Awake does not override the Sleep command or keep a closed laptop awake. It is off when the app launches and ends when the app quits.

## Lock Keyboard

Enable **Lock Keyboard** before cleaning your keys. On first use:

1. Open **System Settings > Privacy & Security > Accessibility**.
2. Enable MacGiver.
3. Return to MacGiver and enable **Lock Keyboard** again.

Every key is blocked, including the volume, brightness, and media keys, on built-in and external keyboards. The power button and Touch ID are not affected.

To unlock, click **Unlock** in the panel, or hold **both Command keys for 3 seconds**. If MacGiver loses Accessibility access, it unlocks the keyboard and says so.

This is a cleaning utility, not a security or screen lock. It starts disabled when the app launches.

## Keyboard Light

**Keyboard Light** controls the built-in keyboard backlight:

- Turning it off saves the current brightness for this app session.
- Turning it back on restores that saved value.
- If the keyboard starts dark and there is no saved value, turning it on uses 50% brightness.
- While the panel is open, the switch refreshes every two seconds to follow external brightness changes.

A change is confirmed by reading brightness back from the hardware. If brightness cannot be read, the switch is disabled and **Retry Keyboard Light** is available. On a Mac without a built-in backlit keyboard the control is simply unavailable. An unconfirmed write displays an error and refreshes the observed state.

The saved brightness is not persisted across launches. Quitting does not explicitly restore brightness. Automatic-brightness and idle-dimming preferences are not changed, although a manual brightness override can take precedence over automatic adjustment.

Backlight control depends on the private CoreBrightness framework. Availability can change with macOS or hardware, and external keyboard lighting is not controlled.

## Mac battery

Click the battery tile to see:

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

Choose **Charge** or **Power**, then **15m**, **1h**, or **6h**. Move the pointer over the chart to inspect a reading.

Readings are taken every five seconds while the panel is open and once a minute while it is closed. History begins at launch, retains up to six hours in memory, and is cleared on quit. Sleep/wake transitions, long sampling gaps, and missing measurements break the chart line.

## Alerts

Turn on **Settings > General > Alert me about low battery and storage** to get a notification at 20% battery on battery power, or when the startup disk is 90% full. Each alert appears once until the level recovers. Alerts are off by default.

## Permissions and data

**Settings > Permissions** lists every permission, what needs it, and a button to open the right page in System Settings. macOS asks the first time you use a feature.

| Permission | Used for |
| --- | --- |
| Accessibility | Lock Keyboard and the media keys at the notch. Blocked keys are discarded, not recorded. |
| Screen Recording | Text Extractor. |
| System Audio Recording | App volume. It does not use the microphone. |
| Automation | Artwork and progress from Safari, Music, and Spotify at the notch. |

There is no account, analytics service, or network backend. MacGiver itself contacts GitHub only for the release check. Homebrew uses the network for its own work, and a connected media source can supply a link to its artwork. Battery and storage history stay in memory. App volume levels and settings are saved on this Mac.

## Mac storage

The storage summary reports the startup disk exposed by macOS:

| Reading | Meaning |
| --- | --- |
| Used | Space currently occupied on the startup disk. |
| Free space | Space available to store files. |
| Total capacity | The complete capacity reported for the startup disk. |

Free space matches what macOS can make available for important use, including space it can purge. No files are scanned, opened, uploaded, or modified. If macOS does not provide valid total and free capacities, the panel shows **Storage unavailable** instead of fabricating a percentage.

### Storage history

Choose **15m**, **1h**, or **6h** and move the pointer over the chart to inspect a reading. The scale zooms in on the sampled range so that small changes are visible. Readings are taken every five seconds while the panel is open and once a minute while it is closed. History begins at launch, retains up to six hours in memory, and is cleared on quit. Sleep/wake transitions, long sampling gaps, and missing measurements break the chart line.

## App volume mixer

Open **App volume** to see running applications, with those playing audio first. Drag a slider to change one app, or use the speaker button to mute it.

MacGiver remembers the level of each app and applies it again when the app reopens. It keeps working with the panel closed and when you switch output devices.

Audio passes through MacGiver only for apps that are muted or below 100%. Every other app plays untouched. When a muted or lowered app starts to play, a brief moment can be heard at full volume before the mixer takes over. The first change may ask for **System Audio Recording** permission. MacGiver does not choose the output device; macOS does.

## Troubleshooting

| Symptom | What to check |
| --- | --- |
| No app window or Dock icon | Open MacGiver from its menu bar icon. This is the intended interface. |
| The keyboard is locked and the pointer is unavailable | Hold both Command keys for 3 seconds. |
| Lock Keyboard will not enable | Grant Accessibility permission, then try the switch again. If macOS still rejects the event tap, relaunch and retry. |
| Keyboard brightness is unavailable | Confirm the Mac has a built-in backlit keyboard, then click **Retry Keyboard Light**. The private interface may be unavailable on that system. |
| Keep Awake allows the display to turn off | Select **Keep the display on too** in the timer menu. |
| Time remaining says **Estimating…** | macOS has not supplied a usable estimate. MacGiver does not invent one. |
| History is empty after launch | Samples accumulate during the current run. The chart shows a point immediately and a line after the next sample; previous sessions are not retained. |
| Storage is unavailable | Check that macOS can report file-system capacity for the startup disk. MacGiver does not scan files or substitute an estimate. |
| App volume is unavailable | Allow MacGiver under **System Audio Recording**, then open the mixer and use **Refresh applications**. A usable macOS output must also be connected. |

For build or signing failures, see [development troubleshooting](development.md#build-troubleshooting).
