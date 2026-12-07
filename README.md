# Mouse Battery

A tiny macOS menu-bar app that shows the battery of a **Keychron mouse** connected through its 2.4 GHz
**Keychron Link** dongle.

| 80% | 45%, charging | 22%, charging | 8% |
|:---:|:---:|:---:|:---:|
| <img src="docs/icon-80.png" width="88"> | <img src="docs/icon-45-charging.png" width="88"> | <img src="docs/icon-22-charging.png" width="88"> | <img src="docs/icon-8.png" width="88"> |

## Supported mice

Mice on the 1K Keychron Link dongle, either the Type-A (`3434:D030`) or the Type-C (`3434:D031`) version:
M1, M2, M2 mini, M3, M3 mini, M6 and M7. The menu shows which model is connected.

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
- Updates the moment you plug in, unplug, or the level changes. The dongle pushes those events, and the app
  listens for them. It also notices when the dongle is plugged in or removed, and when the mouse is connected
  by cable.
- If the dongle stops answering battery requests, the icon shows a warning and the menu says
  "Battery unavailable — replug the dongle". The mouse itself keeps working: moving it only needs a one-way
  link, while battery needs the dongle to get a reply from the mouse. When this happens, Keychron's own
  launcher usually can't connect either. Moving the mouse sometimes brings it back after a short while.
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

Two command-line checks:

```sh
"/Applications/Mouse Battery.app/Contents/MacOS/MouseBattery" --read                    # prints e.g. ok(42, charging: false, model: "Keychron M6")
"/Applications/Mouse Battery.app/Contents/MacOS/MouseBattery" --icon 22 1 /tmp/icon.png  # renders the icon at 4x
```

## How it works

The dongle (USB `3434:D030` or `3434:D031`) exposes a vendor HID interface on usage page `0x8C`. This protocol was worked out
by watching launcher.keychron.com:

| What | Report | Bytes |
|---|---|---|
| Ask for battery | set feature `0x51` | `06 00 …` (20 bytes) |
| Answer | get feature `0x51` | `51 06 01 00 <vid lo> <vid hi> <pid lo> <pid hi> …`, byte 11 = %, byte 12 = `01` while charging. The vendor/product ID belongs to the mouse and names the model (`D03F` = M6) |
| Pushed on change | input `0x54` | `54 e2 01 <b3> <state> <pct> …`, state `00` battery / `01` charging / `02` unplug transition. Byte 3 flips between `01` and `02`, and an all-zero `54 00 …` frame also appears; their meaning is unknown and the app ignores them |

One IOKit HID manager watches the dongle and the mouse's own USB product IDs:

- **Dongle appears** (launch, plug-in, another port, re-enumeration after sleep): read the battery.
- **Dongle disappears:** show "Keychron Link dongle not found".
- **Pushed `0x54` report:** update the level and charging state.
- **Mouse appears on USB** (plugged in by cable): show it as charging. On a data cable the mouse switches to a
  wired connection, and the answer's byte 12 then stays `00` even though the pushed state says charging. A
  cabled mouse is on USB power, so its presence is the reliable signal.

The app also reads when you open the menu, and every 15 minutes. That 15-minute read is what notices a dongle
that has stopped answering, because a silent dongle pushes nothing. Re-enumerating the dongle from software
didn't bring a silent dongle back, so the app doesn't try.

## Credits

The model table and the reply checks come from
[Wireless-Device-Battery-Monitor](https://github.com/krisgfx9/Wireless-Device-Battery-Monitor), a Windows tray app
that covers many more devices. No code was copied, only the protocol facts it documents.

## License

MIT, see [LICENSE](LICENSE).
