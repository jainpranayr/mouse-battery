# Mouse Battery

A tiny macOS menu-bar app that shows the battery of a **Keychron M6** mouse connected through its 2.4 GHz
**Keychron Link** dongle.

- The icon is a mouse that fills from the bottom to the charge level: **red** below 10%, **amber** below 30%,
  **green** otherwise. A bolt on its edge means it's charging. The percentage is shown next to it.
- Updates the moment you plug in, unplug, or the level changes. The dongle pushes those events, and the app
  listens for them.
- If the dongle stops answering (it can get stuck after the Mac sleeps), the app reconnects it once by itself.
  This is the same as unplugging it and plugging it back in. If that doesn't help, the icon shows a warning
  and the menu says to replug it.
- Menu: status line · Reconnect dongle · Quit.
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
"/Applications/Mouse Battery.app/Contents/MacOS/MouseBattery" --read                    # prints e.g. ok(42, charging: false)
"/Applications/Mouse Battery.app/Contents/MacOS/MouseBattery" --icon 22 1 /tmp/icon.png  # renders the icon at 4x
```

## How it works

The dongle (USB `3434:d031`) exposes a vendor HID interface on usage page `0x8C`. This protocol was worked out
by watching launcher.keychron.com:

| What | Report | Bytes |
|---|---|---|
| Ask for battery | set feature `0x51` | `06 00 …` (20 bytes) |
| Answer | get feature `0x51` | `51 06 …`, byte 11 = %, byte 12 = `01` while charging |
| Pushed on change | input `0x54` | `54 e2 01 01 <state> <pct> …`, state `00` battery / `01` charging / `02` unplug transition |

The app reads the battery at launch, when you open the menu, 5 s after the Mac wakes, and every 15 minutes as
a fallback. Between those reads it relies on the pushed `0x54` reports. When a read gets no answer, it
re-enumerates the dongle through IOKit's `USBDeviceReEnumerate`, which doesn't need root, and tries again.

Other Keychron mice that use the same Link dongle may work, but only the M6 has been tested.
