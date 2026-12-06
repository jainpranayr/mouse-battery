// Mouse Battery: menu-bar battery for Keychron mice on the 1K "Keychron Link" 2.4G dongle (3434:d030 Type-A,
// 3434:d031 Type-C): M1, M2, M2 mini, M3, M3 mini, M6, M7. Tested on an M6 on d031.
// Protocol (verified against launcher.keychron.com, 6-Dec): feature report 0x51 [06, 0…], then get 0x51 until the
// reply starts 51 06. Reply: [2] 01 = ok, [4..5] mouse vendor id (LE, 3434), [6..7] mouse product id (LE, names
// the model), [11] battery %, [12] 01 = charging. Model table + the ok/vendor checks: Wireless-Device-Battery-
// Monitor (github.com/krisgfx9/Wireless-Device-Battery-Monitor, src/drivers/keychron.cpp, "PollLegacy").
// If the dongle stops answering (seen 6-Dec: even launcher.keychron.com could not connect while the mouse kept working),
// show a warning. No automatic re-enumerate: it did not help and dropped the mouse for ~1 s on every poll.
// `MouseBattery --read` prints one reading and exits (CLI check).
import AppKit
import IOKit.hid
import ServiceManagement

let VID = 0x3434, DONGLE_PIDS = [0xd030, 0xd031]
let dongleMatch = DONGLE_PIDS.map { [kIOHIDVendorIDKey: VID, kIOHIDProductIDKey: $0, kIOHIDPrimaryUsagePageKey: 0x8C] } as CFArray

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
let barFont = NSFont.menuBarFont(ofSize: 0) // standard menu-bar text size, same as other status items

enum Reading { case ok(Int, charging: Bool, model: String), noDongle, noReply }

func readBattery() -> Reading {
    let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    IOHIDManagerSetDeviceMatchingMultiple(m, dongleMatch)
    IOHIDManagerOpen(m, 0)
    defer { IOHIDManagerClose(m, 0) }
    guard let dev = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>)?.first else { return .noDongle }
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
    let img = NSImage(size: NSSize(width: 22, height: 18), flipped: false) { _ in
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
    print(readBattery()); exit(0)
}

final class App: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let status = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    var last: (pct: Int, at: Date)?
    var model = "Keychron mouse" // from the last polled reply; pushed reports don't carry it
    var reconnecting = false

    func applicationDidFinishLaunching(_ n: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(status)
        menu.addItem(.separator())
        let reconnectItem = NSMenuItem(title: "Reconnect dongle", action: #selector(reconnectNow), keyEquivalent: "r")
        reconnectItem.target = self
        menu.addItem(reconnectItem)
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApp.terminate), keyEquivalent: "q"))
        item.menu = menu
        item.autosaveName = "mousebattery" // remembers the ⌘-drag position
        item.button?.imagePosition = .imageLeading

        // Login Item: register once; afterwards System Settings owns the on/off switch.
        if !UserDefaults.standard.bool(forKey: "loginItemRegistered") {
            try? SMAppService.mainApp.register()
            UserDefaults.standard.set(true, forKey: "loginItemRegistered")
        }

        Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { [weak self] _ in self?.refresh() }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { self?.refresh() } // let USB settle after wake
        }
        listen()
        refresh()
    }

    // Event-driven: the dongle pushes input report 0x54 `54 e2 01 01 <state> <pct> …` whenever charging state or %
    // changes (state 00 = on battery, 01 = charging, 02 = brief transition on unplug; seen 6-Dec). A manager-level
    // callback keeps working across replug / re-enumerate. The polled reads stay as a fallback + "not answering" check.
    let listener = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    func listen() {
        IOHIDManagerSetDeviceMatchingMultiple(listener, dongleMatch)
        IOHIDManagerRegisterInputReportCallback(listener, { ctx, _, _, _, _, rep, len in
            guard len >= 6, rep[0] == 0x54, rep[1] == 0xe2, rep[5] <= 100, let ctx else { return }
            Unmanaged<App>.fromOpaque(ctx).takeUnretainedValue().update(pct: Int(rep[5]), charging: rep[4] == 1)
        }, Unmanaged.passUnretained(self).toOpaque())
        IOHIDManagerScheduleWithRunLoop(listener, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) // also while menu is open
        IOHIDManagerOpen(listener, 0)
    }

    func update(pct: Int, charging: Bool) {
        last = (pct, Date())
        show(pct: pct, charging: charging, line: "\(model): \(pct)%\(charging ? " (charging)" : "") · read \(time(Date()))")
    }

    func menuWillOpen(_ m: NSMenu) { refresh() }

    // Opening the app while it runs (Spotlight, `open`, `mousebat`) quits it → launching = toggle.
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool {
        NSApp.terminate(nil); return false
    }

    @objc func reconnectNow() { reconnect() }

    func refresh() {
        guard !reconnecting else { return }
        switch readBattery() {
        case .ok(let p, let charging, let m):
            model = m
            update(pct: p, charging: charging)
        case .noDongle:
            warn("Keychron Link dongle not found")
        case .noReply:
            warn("Battery unavailable — replug the dongle")
        }
    }

    func reconnect() {
        reconnecting = true
        status.title = "Reconnecting dongle…"
        DONGLE_PIDS.forEach { _ = reenumerateUSB(Int32(VID), Int32($0)) } // only the plugged-in one exists
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            self.reconnecting = false
            self.refresh()
        }
    }

    func show(pct: Int, charging: Bool, line: String) {
        status.title = line
        item.button?.image = mouseIcon(pct: pct, charging: charging)
        let color: NSColor = pct < 10 ? .systemRed : pct < 30 ? .systemOrange : .labelColor // same thresholds as the icon
        item.button?.attributedTitle = NSAttributedString(string: " \(pct)%", attributes: [.foregroundColor: color, .font: barFont])
    }

    func warn(_ msg: String) {
        status.title = msg + (last.map { " · last \($0.pct)% at \(time($0.at))" } ?? "")
        item.button?.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: msg)
        item.button?.attributedTitle = NSAttributedString(string: last.map { " \($0.pct)%" } ?? "", attributes: [.font: barFont])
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
