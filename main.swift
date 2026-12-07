// Mouse Battery: menu-bar battery for Keychron mice on the 1K "Keychron Link" 2.4G dongle (3434:d030 Type-A,
// 3434:d031 Type-C): M1, M2, M2 mini, M3, M3 mini, M6, M7. Tested on an M6 on d031.
// Shows only what the dongle pushes (input report 0x54). It never asks for the battery: the dongle answers that
// query (feature 0x51 [06]) from a cache, with the same bytes whether the mouse is on or off (seen 7-Dec), so a
// queried level can be stale. Until the first push after launch or a dongle replug, the menu bar waits.
import AppKit
import IOKit.hid
import ServiceManagement

let VID = 0x3434, DONGLE_PIDS = [0xd030, 0xd031]
// The mice's own USB product ids: they show up when the mouse is plugged in by cable.
let MOUSE_PIDS = [0xd032, 0xd033, 0xd035, 0xd036, 0xd03b, 0xd03d, 0xd03e, 0xd03f, 0xd044]

let mouseOffMsg = "Mouse disconnected — switched off or out of range"
let waitingMsg = "Waiting for the mouse — switch it off and on to show the battery now"
let barFont = NSFont.menuBarFont(ofSize: 12) // a notch under the standard menu-bar size (~14), to sit tight next to the icon

// One HID manager watches the dongle's vendor interface (page 0x8C) and the mouse itself on a USB cable.
func makeHIDManager() -> IOHIDManager {
    let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    let dongle = DONGLE_PIDS.map { [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: $0, kIOHIDPrimaryUsagePageKey: 0x8C] }
    let wired = MOUSE_PIDS.map { [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: $0] }
    IOHIDManagerSetDeviceMatchingMultiple(m, (dongle + wired) as CFArray)
    return m
}

func isDongle(_ dev: IOHIDDevice) -> Bool {
    DONGLE_PIDS.contains(IOHIDDeviceGetProperty(dev, kIOHIDProductIDKey as CFString) as? Int ?? 0)
}

// Mouse-shaped battery: the body fills from the bottom to `pct` (red <10, amber <30, else green);
// while charging a big bolt overlaps the bottom-right edge with a cut-out halo.
// Drawn at display time so labelColor follows the light/dark menu bar.
func mouseIcon(pct: Int, charging: Bool) -> NSImage {
    // 17 pt wide on battery; 22 pt while charging so the bolt has room on the right; + 4 pt gap before the percentage.
    let img = NSImage(size: NSSize(width: (charging ? 22 : 17) + 4, height: 18), flipped: false) { _ in
        let fg = NSColor.labelColor
        let fill: NSColor = pct < 10 ? .systemRed : pct < 30 ? .systemOrange : .systemGreen // level only; the bolt shows charging
        let body = NSRect(x: 5.5, y: 1.5, width: 11, height: 15)
        let shape = { (r: NSRect) in NSBezierPath(roundedRect: r, xRadius: r.width / 2, yRadius: r.width / 2) }
        let inner = body.insetBy(dx: 1.5, dy: 1.5)
        NSGraphicsContext.saveGraphicsState()
        shape(inner).addClip()
        fill.setFill()
        NSRect(x: inner.minX, y: inner.minY, width: inner.width, height: inner.height * CGFloat(min(pct, 100)) / 100).fill()
        NSGraphicsContext.restoreGraphicsState()
        fg.setStroke()
        let outline = shape(body); outline.lineWidth = 1.2; outline.stroke()
        let split = NSBezierPath() // button split
        split.move(to: NSPoint(x: body.midX, y: body.maxY - 0.6)); split.line(to: NSPoint(x: body.midX, y: body.maxY - 5.5))
        split.lineWidth = 1.2; split.stroke()
        guard charging else { return true }
        let box = NSRect(x: 11, y: 0, width: 11, height: 15)
        let bolt = NSBezierPath()
        for (i, (x, y)) in [(0.62, 1.0), (0.08, 0.42), (0.44, 0.42), (0.34, 0.0), (0.92, 0.60), (0.56, 0.60)].enumerated() {
            let pt = NSPoint(x: box.minX + x * box.width, y: box.minY + y * box.height)
            i == 0 ? bolt.move(to: pt) : bolt.line(to: pt)
        }
        bolt.close(); bolt.lineJoinStyle = .round
        NSGraphicsContext.current?.compositingOperation = .destinationOut // halo
        bolt.lineWidth = 2.5; bolt.stroke()
        NSGraphicsContext.current?.compositingOperation = .sourceOver
        fg.setFill(); bolt.fill()
        return true
    }
    img.accessibilityDescription = "Mouse battery \(pct)%\(charging ? ", charging" : "")"
    return img
}

// `--icon <pct> <0|1> <out.png>` renders the menu-bar icon at 4x for eyeballing.
if let i = CommandLine.arguments.firstIndex(of: "--icon") {
    let a = CommandLine.arguments
    let icon = mouseIcon(pct: Int(a[i + 1])!, charging: a[i + 2] == "1")
    let px = NSSize(width: icon.size.width * 4, height: icon.size.height * 4)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(px.width), pixelsHigh: Int(px.height), bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSColor(calibratedRed: 0.27, green: 0.38, blue: 0.52, alpha: 1).setFill(); NSRect(origin: .zero, size: px).fill()
    NSAppearance(named: .darkAqua)!.performAsCurrentDrawingAppearance { icon.draw(in: NSRect(origin: .zero, size: px)) }
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: a[i + 3])); exit(0)
}

final class App: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    var last: (pct: Int, at: Date)?
    let hid = makeHIDManager()
    var dongle: IOHIDDevice? // set/cleared by the matching/removal callbacks
    // Charging = the pushed state OR the mouse on a USB cable. A cabled mouse is on USB power, so its presence is a
    // reliable signal even when the dongle sends nothing.
    var dongleCharging = false
    var wired = Set<ObjectIdentifier>() // the cabled mouse's HID interfaces (it exposes several)
    var notice: String? // set while there is no level to show; a cable change must not hide it

    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        menu.addItem(status)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate), keyEquivalent: "q"))
        item.menu = menu
        item.autosaveName = "mousebattery" // remembers the ⌘-drag position
        item.button?.imagePosition = .imageLeading
        item.button?.imageHugsTitle = true // no extra gap between the icon and the percentage

        // Login Item: register once; afterwards System Settings owns the on/off switch.
        if !UserDefaults.standard.bool(forKey: "loginItemRegistered") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemRegistered")
        }

        startHID()
        if dongle == nil { blank("Keychron Link dongle not found", "exclamationmark.triangle") }
    }

    // Event-driven, all on one manager:
    // - dongle appears (launch, plug-in, port change, re-enumeration after wake) → wait for its first push;
    // - dongle disappears → warn;
    // - the dongle pushes input report 0x54 `54 e2 01 <link> <state> <pct> …` whenever the link, charging state or %
    //   changes. link 01 = mouse connected, 02 = mouse switched off / out of range (seen 7-Dec); state 00 = on battery,
    //   01 = charging, 02 = brief transition on unplug. An all-zero `54 00 …` frame follows a reconnect; ignored.
    static func from(_ ctx: UnsafeMutableRawPointer?) -> App { Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue() }

    func startHID() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(hid, { ctx, _, _, dev in
            let a = App.from(ctx)
            if isDongle(dev) { a.dongle = dev; a.blank(waitingMsg, "computermouse") } else { a.wired.insert(ObjectIdentifier(dev)); a.render() }
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(hid, { ctx, _, _, dev in
            let a = App.from(ctx)
            if a.dongle === dev { a.dongle = nil; a.blank("Keychron Link dongle not found", "exclamationmark.triangle") }
            else { a.wired.remove(ObjectIdentifier(dev)); a.render() }
        }, me)
        IOHIDManagerRegisterInputReportCallback(hid, { ctx, _, _, _, _, rep, len in
            guard len >= 6, rep[0] == 0x54, rep[1] == 0xe2, rep[5] <= 100 else { return }
            let a = App.from(ctx)
            if rep[3] == 2 { a.blank(mouseOffMsg, "exclamationmark.triangle") } else { a.update(pct: Int(rep[5]), charging: rep[4] == 1) }
        }, me)
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) // also while menu is open
        IOHIDManagerOpen(hid, 0)
    }

    func update(pct: Int, charging: Bool) {
        last = (pct, Date())
        dongleCharging = charging
        notice = nil
        render()
    }

    func render() {
        guard notice == nil, let last else { return }
        let charging = dongleCharging || !wired.isEmpty
        show(pct: last.pct, charging: charging,
             line: "Mouse: \(last.pct)%\(charging ? " (charging)" : "") · updated \(time(last.at))")
    }

    // Opening the app while it runs (Spotlight, `open`, `mousebat`) quits it → launching = toggle.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.terminate(nil); return false
    }

    func show(pct: Int, charging: Bool, line: String) {
        status.title = line
        item.button?.image = mouseIcon(pct: pct, charging: charging)
        let color: NSColor = pct < 10 ? .systemRed : pct < 30 ? .systemOrange : .labelColor // same thresholds as the icon
        item.button?.attributedTitle = NSAttributedString(string: "\(pct)%", attributes: [.foregroundColor: color, .font: barFont])
    }

    // No level to show: icon + reason only. Any stored level is dropped; only a fresh push shows one again.
    func blank(_ msg: String, _ symbol: String) {
        notice = msg
        last = nil
        status.title = msg
        item.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: msg)
        item.button?.attributedTitle = NSAttributedString(string: "")
    }

    func time(_ d: Date) -> String { d.formatted(date: .omitted, time: .shortened) }
}

// single instance: hold an exclusive lock for the process lifetime
let lockFD = open(NSTemporaryDirectory() + "mousebattery.lock", O_CREAT | O_RDWR, 0o600)
if lockf(lockFD, F_TLOCK, 0) != 0 { exit(0) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
let delegate = App()
app.delegate = delegate
app.run()
