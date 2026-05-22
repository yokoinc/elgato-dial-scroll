# Dial Scroll — Stream Deck + plugin

A configurable dial for the Stream Deck +: rotation sends a keystroke per tick with a **tunable acceleration curve**, the dial **push** and touch **tap** send their own configurable keys, all with **Ctrl/Alt/Shift** modifiers and an optional **per-app filter** based on the foreground window title.

Originally built to scroll through radiology imaging studies one image at a time — more precise than a regular mouse scroll wheel.

100% PowerShell + .NET via P/Invoke `SendInput` — **no dev tools required**, neither to use nor to build the plugin. Everything fits in `plugin.ps1`.

## Supported platforms

| OS | Status | Notes |
|---|---|---|
| Windows 10 / 11 | ✅ Supported | Reference platform — this is what ships. |
| macOS | ❌ Not supported | Doable but would require a Swift rewrite: the Win32 APIs used here (`SendInput`, `GetForegroundWindow` from `user32.dll`) don't exist on macOS. A Mac port would need `CGEventPost` + `NSWorkspace`, plus Accessibility permission handling. |
| Linux | ❌ Out of scope | Elgato's Stream Deck software doesn't run on Linux, so the `.streamDeckPlugin` format can't be loaded there. The Linux community uses [`streamdeck-ui`](https://github.com/streamdeck-linux-gui/streamdeck-linux-gui) (Python), with a completely different plugin system — that would be a separate project, not a port. |

## Installation

1. Quit the Stream Deck application.
2. Double-click `com.cuffe.dialscroll.streamDeckPlugin`.
3. The Stream Deck app will prompt to install (an "unverified author" warning is expected for any plugin outside the Marketplace — accept).
4. Drag the **Scroll par tick** action onto a dial on your Stream Deck +.

## Settings (Property Inspector)

| Section | Setting | Effect |
|---|---|---|
| General | Screen title | Text shown on the dial's touch screen |
| General | App filter | If non-empty, keystrokes are only sent when the foreground window's title contains this text |
| Rotation | Clockwise / counter-clockwise key | Key sent per tick in each direction |
| Rotation | Ctrl / Alt / Shift modifiers | Combos (e.g. Ctrl+→) |
| Rotation | Acceleration curve | Exponent of a power function (see below) |
| Rotation | Delay between keystrokes | Pause in ms between successive presses |
| Rotation | Cap per event | Hard limit on keystrokes per rotation event |
| Push | Key + modifiers | Action triggered when the dial is pressed |
| Tap | Key + modifiers | Action triggered when the touch strip is tapped |

Settings are **per-dial**: two dials can share the same action with different configs.

## Acceleration curve

The Stream Deck + firmware already groups fast ticks into a single event with `ticks > 1`. The plugin then applies a power curve to that count:

```
presses = round(ticks ^ curve)
```

With the **Medium (1.30)** preset:

| ticks received | keystrokes sent |
|---:|---:|
| 1 | 1 |
| 3 | 4 |
| 5 | 8 |
| 10 | 20 |
| 15 | 30 |

At 1 or 2 ticks (slow rotation), every curve yields near-identity, so precision is preserved. Amplification only kicks in on bursts (fast rotation).

## Diagnostics

A log file is written for every event received:

```
%APPDATA%\Elgato\StreamDeck\Plugins\com.cuffe.dialscroll.sdPlugin\plugin.log
```

Set `$script:Debug = $true` at the top of `plugin.ps1` to also log ignored events (app-filter mismatches, `dialDown` with no key assigned, etc.).

## Author

Grégory Cuffel — personal code, no support guaranteed. Do whatever you want with it.
