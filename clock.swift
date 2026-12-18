// FloatingClock — a round analog clock that floats above every window,
// with a queue of timers that run one after another.
//
//   • Drag the clock to move it.
//   • Click the clock to open/close the Timers panel.
//   • Right-click for size options and Quit.
//
// Build: swiftc -O clock.swift -o FloatingClock

import Cocoa

// Fluorescent lime-green face, hot-pink accents
let neon = NSColor(srgbRed: 0.22, green: 1.0, blue: 0.08, alpha: 1)
let pink = NSColor(srgbRed: 1.0, green: 0.08, blue: 0.58, alpha: 1)

func formatTime(_ s: Double) -> String {
    let t = Int(ceil(max(0, s)))
    let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

// MARK: - Timer queue

struct TimerItem { var name: String; var seconds: Double }

final class TimerQueue {
    private(set) var items: [TimerItem] = []
    private(set) var index = -1
    private var endDate: Date?
    private var pausedRemaining: Double?
    private var warned = false
    private(set) var finishedAll = false
    private(set) var flashUntil: Date?

    var isActive: Bool { index >= 0 && index < items.count }
    var isPaused: Bool { pausedRemaining != nil }
    var current: TimerItem? { isActive ? items[index] : nil }
    var upNext: TimerItem? { index + 1 < items.count && index >= 0 ? items[index + 1] : nil }
    var remaining: Double {
        if let p = pausedRemaining { return p }
        guard let e = endDate else { return 0 }
        return max(0, e.timeIntervalSinceNow)
    }
    var fraction: Double {
        guard let c = current, c.seconds > 0 else { return 0 }
        return remaining / c.seconds
    }
    var isFlashing: Bool { (flashUntil?.timeIntervalSinceNow ?? 0) > 0 }

    /// One timer per line. The time goes at the end of the line:
    ///   "Card game 40 min", "Break 5", "Mock interview 1.5h", or rows pasted from a table.
    static func parse(_ text: String) -> [TimerItem] {
        let re = try! NSRegularExpression(
            pattern: #"(\d+(?:\.\d+)?)\s*(h|hr|hrs|hours?|m|mins?|minutes?)?\s*$"#,
            options: [.caseInsensitive])
        var out: [TimerItem] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.lowercased().hasPrefix("total") { continue }
            let ns = line as NSString
            guard let m = re.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else { continue }
            let value = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let unit = m.range(at: 2).location != NSNotFound ? ns.substring(with: m.range(at: 2)).lowercased() : "m"
            let secs = unit.hasPrefix("h") ? value * 3600 : value * 60
            guard secs > 0 else { continue }
            var name = ns.substring(to: m.range.location)
                .trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: "-–—:,|")))
            // Drop a leading row number like "1  " or "2." from pasted tables
            if let r = name.range(of: #"^\d+[\s.)]+"#, options: .regularExpression), !name[r.upperBound...].isEmpty {
                name = String(name[r.upperBound...])
            }
            if name.isEmpty { name = "Timer \(out.count + 1)" }
            out.append(TimerItem(name: name, seconds: secs))
        }
        return out
    }

    func start(_ newItems: [TimerItem]) {
        items = newItems
        index = -1
        finishedAll = false
        advance()
    }

    private func advance() {
        index += 1
        pausedRemaining = nil
        warned = false
        if isActive {
            endDate = Date().addingTimeInterval(items[index].seconds)
        } else {
            endDate = nil
            finishedAll = !items.isEmpty
        }
    }

    func skip() {
        guard isActive else { return }
        advance()
    }

    func togglePause() {
        guard isActive else { return }
        if let p = pausedRemaining {
            endDate = Date().addingTimeInterval(p)
            pausedRemaining = nil
        } else {
            pausedRemaining = remaining
        }
    }

    func stop() {
        items = []
        index = -1
        endDate = nil
        pausedRemaining = nil
        finishedAll = false
    }

    /// Called a few times a second.
    func tick() {
        guard isActive, !isPaused else { return }
        let left = remaining
        if !warned && left <= 60 && items[index].seconds > 120 {
            warned = true
            NSSound(named: "Tink")?.play()          // 1-minute warning
        }
        if left <= 0 {
            flashUntil = Date().addingTimeInterval(4)
            advance()
            NSSound(named: isActive ? "Glass" : "Hero")?.play()
        }
    }
}

let queue = TimerQueue()

// MARK: - Clock face

final class ClockView: NSView {
    private var timer: Timer?
    var onClick: (() -> Void)?

    private var downMouse = NSPoint.zero
    private var downOrigin = NSPoint.zero
    private var dragged = false

    override init(frame: NSRect) {
        super.init(frame: frame)
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
            self?.needsDisplay = true
        }
        RunLoop.main.add(timer!, forMode: .common)
    }
    required init?(coder: NSCoder) { fatalError() }

    // Click = open timers, drag = move the clock
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        downMouse = NSEvent.mouseLocation
        downOrigin = window?.frame.origin ?? .zero
        dragged = false
    }
    override func mouseDragged(with event: NSEvent) {
        let p = NSEvent.mouseLocation
        let dx = p.x - downMouse.x, dy = p.y - downMouse.y
        if abs(dx) + abs(dy) > 3 { dragged = true }
        if dragged { window?.setFrameOrigin(NSPoint(x: downOrigin.x + dx, y: downOrigin.y + dy)) }
    }
    override func mouseUp(with event: NSEvent) {
        if !dragged { onClick?() }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let size = min(bounds.width, bounds.height)
        let inset: CGFloat = 4
        let rect = NSRect(x: (bounds.width - size) / 2 + inset, y: (bounds.height - size) / 2 + inset,
                          width: size - inset * 2, height: size - inset * 2)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        let now = Date()

        // Face (flashes pink when a timer finishes)
        var face = neon
        if queue.isFlashing && Int(now.timeIntervalSinceReferenceDate * 3) % 2 == 0 { face = pink }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.4).cgColor)
        face.setFill()
        NSBezierPath(ovalIn: rect).fill()
        ctx.restoreGState()

        // Rim
        NSColor(calibratedWhite: 0, alpha: 0.85).setStroke()
        let rim = NSBezierPath(ovalIn: rect.insetBy(dx: 1.5, dy: 1.5))
        rim.lineWidth = 3
        rim.stroke()

        // Tick marks
        for i in 0..<60 {
            let a = CGFloat(i) / 60 * 2 * .pi
            let major = i % 5 == 0
            let outer = r * 0.86
            let inner = major ? r * 0.73 : r * 0.80
            let p = NSBezierPath()
            p.move(to: CGPoint(x: center.x + sin(a) * inner, y: center.y + cos(a) * inner))
            p.line(to: CGPoint(x: center.x + sin(a) * outer, y: center.y + cos(a) * outer))
            p.lineWidth = major ? max(1.5, r * 0.035) : max(0.5, r * 0.012)
            p.lineCapStyle = .round
            NSColor(calibratedWhite: 0, alpha: major ? 0.9 : 0.45).setStroke()
            p.stroke()
        }

        // Timer: countdown ring around the edge + time left in the face
        if queue.isActive {
            let ringR = r * 0.935
            let track = NSBezierPath()
            track.appendArc(withCenter: center, radius: ringR, startAngle: 0, endAngle: 360)
            track.lineWidth = r * 0.075
            NSColor(calibratedWhite: 0, alpha: 0.15).setStroke()
            track.stroke()

            let frac = CGFloat(queue.fraction)
            let arc = NSBezierPath()
            arc.appendArc(withCenter: center, radius: ringR, startAngle: 90, endAngle: 90 - frac * 360, clockwise: true)
            arc.lineWidth = r * 0.075
            arc.lineCapStyle = .round
            (queue.isPaused ? NSColor.darkGray : (queue.remaining <= 60 ? NSColor.systemRed : pink)).setStroke()
            arc.stroke()

            let text = queue.isPaused ? "⏸ " + formatTime(queue.remaining) : formatTime(queue.remaining)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedDigitSystemFont(ofSize: r * 0.2, weight: .heavy),
                .foregroundColor: NSColor.black,
            ]
            let s = NSAttributedString(string: text, attributes: attrs)
            let sz = s.size()
            s.draw(at: CGPoint(x: center.x - sz.width / 2, y: center.y - r * 0.5 - sz.height / 2))
        }

        // The little dot: pink when timers are running, outline when idle
        let dotR = r * 0.06
        let dotRect = NSRect(x: center.x - dotR, y: center.y + r * 0.5 - dotR, width: dotR * 2, height: dotR * 2)
        let dot = NSBezierPath(ovalIn: dotRect)
        if queue.isActive {
            pink.setFill(); dot.fill()
        } else {
            dot.lineWidth = max(1, r * 0.02)
            NSColor.black.withAlphaComponent(0.6).setStroke(); dot.stroke()
        }

        // Hands
        let comps = Calendar.current.dateComponents([.hour, .minute, .second, .nanosecond], from: now)
        let sec = CGFloat(comps.second!) + CGFloat(comps.nanosecond!) / 1e9
        let min = CGFloat(comps.minute!) + sec / 60
        let hr = CGFloat(comps.hour! % 12) + min / 60

        func hand(_ angle: CGFloat, _ length: CGFloat, _ width: CGFloat, _ color: NSColor, tail: CGFloat = 0.12) {
            let p = NSBezierPath()
            p.move(to: CGPoint(x: center.x - sin(angle) * r * tail, y: center.y - cos(angle) * r * tail))
            p.line(to: CGPoint(x: center.x + sin(angle) * length, y: center.y + cos(angle) * length))
            p.lineWidth = width
            p.lineCapStyle = .round
            color.setStroke()
            p.stroke()
        }

        hand(hr / 12 * 2 * .pi, r * 0.48, max(3, r * 0.08), .black)
        hand(min / 60 * 2 * .pi, r * 0.70, max(2.5, r * 0.055), .black)
        hand(sec / 60 * 2 * .pi, r * 0.78, max(1.5, r * 0.025), pink, tail: 0.18)

        let cap = r * 0.07
        pink.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - cap, y: center.y - cap, width: cap * 2, height: cap * 2)).fill()
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(NSMenuItem(title: "Timers…", action: #selector(AppDelegate.toggleTimers), keyEquivalent: ""))
        m.addItem(.separator())
        for (title, s) in [("Small", 130.0), ("Medium", 170.0), ("Large", 220.0)] {
            let item = NSMenuItem(title: title, action: #selector(AppDelegate.resize(_:)), keyEquivalent: "")
            item.tag = Int(s)
            m.addItem(item)
        }
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Clock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return m
    }
}

// MARK: - Timers panel

final class TimerPanel: NSObject {
    let panel: NSPanel
    private let textView: NSTextView
    private let status = NSTextField(wrappingLabelWithString: "")
    private let startBtn = NSButton(title: "Start", target: nil, action: nil)
    private let pauseBtn = NSButton(title: "Pause", target: nil, action: nil)
    private let skipBtn = NSButton(title: "Skip", target: nil, action: nil)
    private let stopBtn = NSButton(title: "Stop", target: nil, action: nil)

    private static let defaultText = """
    Deep work 50 min
    Break 10 min
    Email 15 min
    Review notes 25 min
    """

    override init() {
        let W: CGFloat = 340, H: CGFloat = 340
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                        styleMask: [.titled, .closable, .utilityWindow, .hudWindow],
                        backing: .buffered, defer: false)
        panel.title = "Timers — run one after another"
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false

        let content = panel.contentView!

        let hint = NSTextField(labelWithString: "One timer per line, minutes at the end (e.g. “Card game 40”).\nYou can paste rows straight from a table.")
        hint.font = .systemFont(ofSize: 11)
        hint.textColor = .secondaryLabelColor
        hint.frame = NSRect(x: 12, y: H - 44, width: W - 24, height: 32)
        content.addSubview(hint)

        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 12, y: 132, width: W - 24, height: H - 44 - 140)
        scroll.borderType = .bezelBorder
        textView = scroll.documentView as! NSTextView
        textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = UserDefaults.standard.string(forKey: "queueText") ?? TimerPanel.defaultText
        content.addSubview(scroll)

        status.frame = NSRect(x: 12, y: 52, width: W - 24, height: 72)
        status.font = .systemFont(ofSize: 12)
        content.addSubview(status)

        super.init()

        let btns = [startBtn, pauseBtn, skipBtn, stopBtn]
        let sels = [#selector(start), #selector(pause), #selector(skip), #selector(stop)]
        let bw = (W - 24 - 18) / 4
        for (i, b) in btns.enumerated() {
            b.target = self
            b.action = sels[i]
            b.bezelStyle = .rounded
            b.frame = NSRect(x: 12 + CGFloat(i) * (bw + 6), y: 14, width: bw, height: 30)
            content.addSubview(b)
        }
        startBtn.keyEquivalent = "\r"
        refresh()
    }

    var isVisible: Bool { panel.isVisible }

    func show(near clock: NSRect) {
        let f = panel.frame
        let screen = (NSScreen.screens.first { $0.frame.intersects(clock) } ?? NSScreen.main!).visibleFrame
        var x = clock.minX - f.width - 8
        if x < screen.minX { x = clock.maxX + 8 }
        var y = clock.maxY - f.height
        y = max(screen.minY, min(y, screen.maxY - f.height))
        x = max(screen.minX, min(x, screen.maxX - f.width))
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(textView)
    }

    func hide() { panel.orderOut(nil) }

    @objc private func start() {
        UserDefaults.standard.set(textView.string, forKey: "queueText")
        let items = TimerQueue.parse(textView.string)
        if items.isEmpty { NSSound.beep(); return }
        queue.start(items)
        refresh()
    }
    @objc private func pause() { queue.togglePause(); refresh() }
    @objc private func skip() { queue.skip(); refresh() }
    @objc private func stop() { queue.stop(); refresh() }

    func refresh() {
        if let c = queue.current {
            var s = "\(queue.isPaused ? "⏸ Paused" : "▶ Now") (\(queue.index + 1)/\(queue.items.count)): \(c.name)\n"
            s += "\(formatTime(queue.remaining)) left"
            if let n = queue.upNext { s += "\nNext: \(n.name) (\(formatTime(n.seconds)))" } else { s += "\nThis is the last one." }
            status.stringValue = s
        } else if queue.finishedAll {
            status.stringValue = "✅ All timers done!"
        } else {
            let items = TimerQueue.parse(textView.string)
            let total = items.reduce(0) { $0 + $1.seconds }
            status.stringValue = "Not running. \(items.count) timer(s), \(formatTime(total)) in total.\nPress Start to run them in order."
        }
        startBtn.title = queue.isActive ? "Restart" : "Start"
        pauseBtn.title = queue.isPaused ? "Resume" : "Pause"
        pauseBtn.isEnabled = queue.isActive
        skipBtn.isEnabled = queue.isActive
        stopBtn.isEnabled = queue.isActive || queue.finishedAll
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSPanel!
    var timers: TimerPanel!
    var ticker: Timer?

    func applicationDidFinishLaunching(_ n: Notification) {
        // Only one clock at a time: if another copy is already running, bring up its timers and quit.
        if let id = Bundle.main.bundleIdentifier {
            let me = NSRunningApplication.current
            if let other = NSRunningApplication.runningApplications(withBundleIdentifier: id).first(where: { $0 != me }) {
                other.activate()
                NSApp.terminate(nil)
                return
            }
        }

        let defaults = UserDefaults.standard
        let size = CGFloat(defaults.double(forKey: "size") == 0 ? 170 : defaults.double(forKey: "size"))
        let screen = NSScreen.main!.visibleFrame
        var origin = CGPoint(x: screen.maxX - size - 20, y: screen.maxY - size - 20)
        if let saved = defaults.string(forKey: "origin") {
            let p = NSPointFromString(saved)
            // Only reuse the saved spot if it's still on a connected screen
            let r = NSRect(origin: p, size: CGSize(width: size, height: size))
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r) }) { origin = p }
        }

        window = NSPanel(contentRect: NSRect(origin: origin, size: CGSize(width: size, height: size)),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar                       // above normal + floating windows
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hidesOnDeactivate = false
        let view = ClockView(frame: NSRect(x: 0, y: 0, width: size, height: size))
        view.onClick = { [weak self] in self?.toggleTimers() }
        window.contentView = view
        window.orderFrontRegardless()

        timers = TimerPanel()

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            UserDefaults.standard.set(NSStringFromPoint(self.window.frame.origin), forKey: "origin")
        }

        setupStatusItem()

        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            queue.tick()
            if self?.timers.isVisible == true { self?.timers.refresh() }
            self?.updateStatusTitle()
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    // MARK: Menu bar icon

    var statusItem: NSStatusItem!
    private var hideItem: NSMenuItem!

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Floating Clock")
            b.imagePosition = .imageLeading
            b.font = .monospacedDigitSystemFont(ofSize: 13, weight: .medium)
        }
        let m = NSMenu()
        func add(_ title: String, _ sel: Selector) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: sel, keyEquivalent: "")
            i.target = self
            m.addItem(i)
            return i
        }
        _ = add("Timers…", #selector(showTimersFromMenu))
        _ = add("Bring Clock Here", #selector(bringClockHere))
        hideItem = add("Hide Clock", #selector(toggleClockVisible))
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Floating Clock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = m
    }

    /// Shows the time left next to the menu bar icon while a timer runs.
    private func updateStatusTitle() {
        guard let b = statusItem?.button else { return }
        let t = queue.isActive ? " " + formatTime(queue.remaining) : ""
        if b.title != t { b.title = t }
    }

    @objc func showTimersFromMenu() {
        if !window.isVisible { toggleClockVisible() }
        timers.show(near: window.frame)
    }

    /// Moves the clock to the top-right of the screen the mouse is on.
    @objc func bringClockHere() {
        let mouse = NSEvent.mouseLocation
        let screen = (NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main!).visibleFrame
        let s = window.frame.width
        window.setFrameOrigin(NSPoint(x: screen.maxX - s - 20, y: screen.maxY - s - 20))
        window.orderFrontRegardless()
        hideItem.title = "Hide Clock"
    }

    @objc func toggleClockVisible() {
        if window.isVisible {
            window.orderOut(nil)
            timers.hide()
            hideItem.title = "Show Clock"
        } else {
            window.orderFrontRegardless()
            hideItem.title = "Hide Clock"
        }
    }

    // Clicking the app icon while the clock is running: show it and open the Timers panel.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        window?.orderFrontRegardless()
        hideItem?.title = "Hide Clock"
        if let timers, !timers.isVisible { timers.show(near: window.frame) }
        return false
    }

    @objc func toggleTimers() {
        if timers.isVisible { timers.hide() } else { timers.show(near: window.frame) }
    }

    @objc func resize(_ sender: NSMenuItem) {
        let s = CGFloat(sender.tag)
        var f = window.frame
        f.origin.y += f.height - s
        f.size = CGSize(width: s, height: s)
        window.setFrame(f, display: true)
        UserDefaults.standard.set(Double(s), forKey: "size")
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon
app.run()
