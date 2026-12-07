// Mouse Battery: menu-bar battery for Keychron mice on the 1K "Keychron Link" 2.4G dongle (3434:d030 Type-A,
// 3434:d031 Type-C): M1, M2, M2 mini, M3, M3 mini, M6, M7. Tested on an M6 on d031.
// Protocol (verified against launcher.keychron.com, 6-Dec): feature report 0x51 [06, 0…], then get 0x51 until the
// reply starts 51 06. Reply: [2] 01 = ok, [4..5] mouse vendor id (LE, 3434), [6..7] mouse product id (LE, names
// the model), [11] battery %, [12] 01 = charging. Model table + the ok/vendor checks: Wireless-Device-Battery-
// Monitor (github.com/krisgfx9/Wireless-Device-Battery-Monitor, src/drivers/keychron.cpp, "PollLegacy").
// If the dongle stops answering (seen 6-Dec: even launcher.keychron.com could not connect while the mouse kept working),
// show a warning. Re-enumerating the dongle from software did not fix that, so the app doesn't try.
// `MouseBattery --read` prints one reading and exits (CLI check).
import AppKit
import IOKit.hid
import ServiceManagement

let VID = 0x3434, DONGLE_PIDS = [0xd030, 0xd031]
// The mice's own product ids (reply bytes 6..7); the same id shows up on USB when the mouse is plugged in by cable.
let MOUSE_PIDS = [0xd032, 0xd033, 0xd035, 0xd036, 0xd03b, 0xd03d, 0xd03e, 0xd03f, 0xd044]

func modelName(_ pid: Int) -> String {
    switch pid {
    case 0xd032, 0xd033: return "Keychron M3"
    case 0xd035: return "Keychron M1"
    case 0xd036, 0xd03e: return "Keychron M3 mini"
    case 0xd03b: return "Keychron M2"
    case 0xd03d: return "Keychron M2 mini"
    case 0xd03f: return "Keychron M6"
    case 0xd044: return "Keychron M7"
    default: return "Keychron mouse"
    }
}
let barFont = NSFont.menuBarFont(ofSize: 12) // a notch under the standard menu-bar size (~14), to sit tight next to the icon

enum Reading { case ok(Int, charging: Bool, model: String), noDongle, noReply }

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

func readBattery(_ dev: IOHIDDevice?) -> Reading {
    guard let dev else { return .noDongle }
    let out: [UInt8] = [0x51, 0x06] + [UInt8](repeating: 0, count: 19)
    guard IOHIDDeviceSetReport(dev, kIOHIDReportTypeFeature, 0x51, out, out.count) == kIOReturnSuccess else { return .noReply }
    var buf = [UInt8](repeating: 0, count: 21)
    for _ in 0..<20 { // dongle may still hold a stale reply to another command; wait for ours
        var len = buf.count
        if IOHIDDeviceGetReport(dev, kIOHIDReportTypeFeature, 0x51, &buf, &len) == kIOReturnSuccess,
           buf[0] == 0x51, buf[1] == 0x06, buf[2] == 0x01, Int(buf[4]) | Int(buf[5]) << 8 == VID, buf[11] <= 100 {
            return .ok(Int(buf[11]), charging: buf[12] == 1, model: modelName(Int(buf[6]) | Int(buf[7]) << 8))
        }
        usleep(20_000)
    }
    return .noReply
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

if CommandLine.arguments.contains("--read") {
    let m = makeHIDManager()
    IOHIDManagerOpen(m, 0)
    print(readBattery((IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.first(where: isDongle))); exit(0)
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    var last: (pct: Int, at: Date)?
    var model = "Keychron mouse" // from the last polled reply; pushed reports don't carry it
    let hid = makeHIDManager()
    var dongle: IOHIDDevice? // set/cleared by the matching/removal callbacks
    // Charging = the dongle's flag OR the mouse on a USB cable. On a data cable the mouse goes wired and the polled
    // reply's byte 12 stays 00 while the pushed state says 01 (seen 7-Dec), so the flag alone would flip the bolt off
    // on the next poll. A cabled mouse is on USB power, so its presence is the reliable signal.
    var dongleCharging = false
    var wired = Set<ObjectIdentifier>() // the cabled mouse's HID interfaces (it exposes several)
    var warning: String? // set while the battery can't be read; a cable change must not hide it

    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        menu.delegate = self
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

        // Fallback only: a dongle that stopped answering sends no pushes, so this is what notices it.
        Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        startHID()
        if dongle == nil { warn("Keychron Link dongle not found") }
    }

    // Event-driven, all on one manager:
    // - dongle appears (launch, plug-in, port change, re-enumeration after wake) → read it;
    // - dongle disappears → warn;
    // - the dongle pushes input report 0x54 `54 e2 01 <b3> <state> <pct> …` whenever charging state or % changes
    //   (state 00 = on battery, 01 = charging, 02 = brief transition on unplug; seen 6-Dec). Byte 3 flips 01/02 and an
    //   all-zero `54 00 …` frame also shows up; their meaning is unknown, so they are ignored.
    static func from(_ ctx: UnsafeMutableRawPointer?) -> App { Unmanaged<App>.fromOpaque(ctx!).takeUnretainedValue() }

    func startHID() {
        let me = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(hid, { ctx, _, _, dev in
            let a = App.from(ctx)
            if isDongle(dev) { a.dongle = dev; a.refresh() } else { a.wired.insert(ObjectIdentifier(dev)); a.render() }
        }, me)
        IOHIDManagerRegisterDeviceRemovalCallback(hid, { ctx, _, _, dev in
            let a = App.from(ctx)
            if a.dongle === dev { a.dongle = nil; a.warn("Keychron Link dongle not found") }
            else { a.wired.remove(ObjectIdentifier(dev)); a.render() }
        }, me)
        IOHIDManagerRegisterInputReportCallback(hid, { ctx, _, _, _, _, rep, len in
            guard len >= 6, rep[0] == 0x54, rep[1] == 0xe2, rep[5] <= 100 else { return }
            App.from(ctx).update(pct: Int(rep[5]), charging: rep[4] == 1)
        }, me)
        IOHIDManagerScheduleWithRunLoop(hid, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) // also while menu is open
        IOHIDManagerOpen(hid, 0)
    }

    func update(pct: Int, charging: Bool) {
        last = (pct, Date())
        dongleCharging = charging
        warning = nil
        render()
    }

    func render() {
        guard warning == nil, let last else { return }
        let charging = dongleCharging || !wired.isEmpty
        show(pct: last.pct, charging: charging,
             line: "\(model): \(last.pct)%\(charging ? " (charging)" : "") · read \(time(last.at))")
    }

    func menuWillOpen(_ m: NSMenu) { refresh() }

    // Opening the app while it runs (Spotlight, `open`, `mousebat`) quits it → launching = toggle.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.terminate(nil); return false
    }

    func refresh() {
        switch readBattery(dongle) {
        case .ok(let p, let charging, let m):
            model = m
            update(pct: p, charging: charging)
        case .noDongle:
            warn("Keychron Link dongle not found")
        case .noReply:
            warn("Battery unavailable — replug the dongle")
        }
    }

    func show(pct: Int, charging: Bool, line: String) {
        status.title = line
        item.button?.image = mouseIcon(pct: pct, charging: charging)
        let color: NSColor = pct < 10 ? .systemRed : pct < 30 ? .systemOrange : .labelColor // same thresholds as the icon
        item.button?.attributedTitle = NSAttributedString(string: "\(pct)%", attributes: [.foregroundColor: color, .font: barFont])
    }

    func warn(_ msg: String) {
        warning = msg
        status.title = msg + (last.map { " · last \($0.pct)% at \(time($0.at))" } ?? "")
        item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: msg)
        item.button?.attributedTitle = NSAttributedString(string: last.map { "\($0.pct)%" } ?? "", attributes: [.font: barFont])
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
