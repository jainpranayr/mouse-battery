# Mouse Battery

A tiny macOS menu-bar app that shows the battery of a **Keychron mouse** connected through its 2.4 GHz
**Keychron Link** dongle.

| 80% | 45%, charging | 22%, charging | 8% |
|:---:|:---:|:---:|:---:|
| <img src="docs/icon-80.png" width="88"> | <img src="docs/icon-45-charging.png" width="88"> | <img src="docs/icon-22-charging.png" width="88"> | <img src="docs/icon-8.png" width="88"> |

## Supported mice

Mice on the 1K Keychron Link dongle, either the Type-A (`3434:D030`) or the Type-C (`3434:D031`) version:
M1, M2, M2 mini, M3, M3 mini, M6 and M7.

Only the **M6** has been tested. The others use the same protocol and model IDs as documented by
[Wireless-Device-Battery-Monitor](https://github.com/krisgfx9/Wireless-Device-Battery-Monitor).

Not supported:

- Keychron 4K and 8K mice, mice on the Ultra-Link or Link-KM receivers, the Nape Pro and the BM25. These use
  different protocols.
- Keychron keyboards. Stock keyboard firmware doesn't report battery through the 2.4 GHz dongle.
- Bluetooth or a cable. The app only looks for the dongle.

## Features

- The icon is a mouse that fills from the bottom to the charge level: **red** below 10%, **amber** below 30%,
  **green** otherwise. A bolt on its edge means it's charging. The percentage is shown next to it.
- Shows only what the dongle reports on its own: the level, charging, and the mouse connecting or disconnecting.
  It never asks the dongle for the battery, because the dongle answers that from a cache, even while the mouse is
  off.
- When the mouse is switched off or out of range, the icon turns into a warning and the percentage disappears.
- After launch, a dongle replug or a wake that resets the dongle, the menu bar shows a plain mouse until the dongle
  next reports. Switching the mouse off and on makes it report right away.
- Menu: status line · Quit.
- Adds itself to Login Items on first launch. Turn that off in System Settings → General → Login Items.
- Opening the app while it's running quits it, so Spotlight works as an on/off toggle.

Single Swift file, no dependencies, no Xcode project. macOS 13 or later.

## Install

Download the zip from the latest release, unzip it, and move **Mouse Battery.app** to `/Applications`.

The app is ad-hoc signed, not notarized, so macOS blocks it the first time. Right-click it and choose **Open**,
or run:

```sh
xattr -d com.apple.quarantine "/Applications/Mouse Battery.app"
```

## Build from source

```sh
./build.sh          # build, install to /Applications, launch
./build.sh --zip    # build only, write build/MouseBattery.zip
```

Needs the Xcode command-line tools (`xcode-select --install`).

Render the icon at 4x to check it:

```sh
"/Applications/Mouse Battery.app/Contents/MacOS/MouseBattery" --icon 22 1 /tmp/icon.png
```

## How it works

The dongle (USB `3434:D030` or `3434:D031`) exposes a vendor HID interface on usage page `0x8C`. Whenever something
changes, it pushes input report `0x54`:

`54 e2 01 <link> <state> <pct> …`

| Byte | Values |
|---|---|
| link | `01` mouse connected · `02` mouse switched off or out of range |
| state | `00` on battery · `01` charging · `02` brief transition on unplug |
| pct | battery level, 0–100 |

An all-zero `54 00 …` frame follows a reconnect; the app ignores it.

The dongle also answers a battery query (set feature `0x51` `06 00 …`, then get feature `0x51`), which is what
Keychron's launcher uses. The app doesn't use it: the answer is the same, byte for byte, with the mouse on or off, so
it can be stale.

One IOKit HID manager watches the dongle and the mouse's own USB product IDs:

- **Dongle appears** (launch, plug-in, another port, re-enumeration after sleep): wait for its first report.
- **Dongle disappears:** show "Keychron Link dongle not found".
- **Pushed `0x54` report:** show the level and charging state, or "Mouse disconnected" when the mouse drops off.
- **Mouse appears on USB** (plugged in by cable): show it as charging. A cabled mouse is on USB power, so its
  presence is a reliable signal.

## Credits

The list of mice and their product IDs come from
[Wireless-Device-Battery-Monitor](https://github.com/krisgfx9/Wireless-Device-Battery-Monitor), a Windows tray app
that covers many more devices. No code was copied, only the protocol facts it documents.

## License

MIT, see [LICENSE](LICENSE).
