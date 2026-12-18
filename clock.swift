// Annoying Clock — a round analog clock that floats above every window,
// with timers (your own list, or Pomodoro) that run one after another,
// and a big "Time's up!" screen you can't ignore.
//
//   • Drag the clock to move it.
//   • Click the clock to open the Timers panel.
//   • Right-click for size options and Quit.
//
// Build: ./build.sh   (or just: swiftc -O clock.swift -o AnnoyingClock)

import Cocoa

// Fluorescent lime-green face, hot-pink accents
let neon = NSColor(srgbRed: 0.22, green: 1.0, blue: 0.08, alpha: 1)
let pink = NSColor(srgbRed: 1.0, green: 0.08, blue: 0.58, alpha: 1)

func formatTime(_ s: Double) -> String {
    let t = Int(ceil(max(0, s)))
    let h = t / 3600, m = (t % 3600) / 60, sec = t % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
}

func formatMinutes(_ m: Double) -> String {
    m == m.rounded() ? "\(Int(m))" : String(format: "%g", m)
}

// MARK: - Settings

enum Prefs {
    static let d = UserDefaults.standard

    static func register() {
        d.register(defaults: [
            "size": 170.0,
            "showOverlay": true,       // big "Time's up!" screen
            "repeatAlarm": true,       // keep ringing until you respond
            "showNumbers": false,      // 1–12 on the analog face
            "digital": false,          // false = analog hands, true = digital numbers
            "snoozeOptions": "5, 10, 15",
            "pomoFocus": 25, "pomoShort": 5, "pomoLong": 15, "pomoRounds": 4, "pomoLongEvery": 4,
            "mode": 0,                 // 0 = my list, 1 = Pomodoro
        ])
    }

    static var showOverlay: Bool { d.bool(forKey: "showOverlay") }
    static var repeatAlarm: Bool { d.bool(forKey: "repeatAlarm") }
    static var showNumbers: Bool { d.bool(forKey: "showNumbers") }
    static var digital: Bool { d.bool(forKey: "digital") }

    /// Snooze buttons on the Time's Up screen, in minutes (up to 4).
    static var snoozeMinutes: [Double] {
        let text = d.string(forKey: "snoozeOptions") ?? ""
        let list = text.split(whereSeparator: { !"0123456789.".contains($0) })
            .compactMap { Double($0) }.filter { $0 > 0 && $0 <= 600 }
        return list.isEmpty ? [5, 10, 15] : Array(list.prefix(4))
    }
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
    /// Time is up and we're waiting for the user to snooze or move on.
    private(set) var waiting = false
    /// Pomodoro offers snooze buttons; a plain list just moves on to the next timer.
    private(set) var snoozeAllowed = true
    var onTimeUp: (() -> Void)?

    var isActive: Bool { index >= 0 && index < items.count }
    var isPaused: Bool { pausedRemaining != nil }
    var current: TimerItem? { isActive ? items[index] : nil }
    var upNext: TimerItem? { index + 1 < items.count && index >= 0 ? items[index + 1] : nil }
    var remaining: Double {
        if waiting { return 0 }
        if let p = pausedRemaining { return p }
        guard let e = endDate else { return 0 }
        return max(0, e.timeIntervalSinceNow)
    }
    /// How long ago the current timer ran out (while waiting for the user).
    var overtime: Double {
        guard waiting, let e = endDate else { return 0 }
        return max(0, -e.timeIntervalSinceNow)
    }
    var fraction: Double {
        guard let c = current, c.seconds > 0 else { return 0 }
        return waiting ? 1 : remaining / c.seconds
    }
    var isFlashing: Bool { waiting || (flashUntil?.timeIntervalSinceNow ?? 0) > 0 }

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

    /// Focus / short break / … / long break.
    static func pomodoro(focus: Int, short: Int, long: Int, rounds: Int, longEvery: Int) -> [TimerItem] {
        let rounds = max(1, rounds), every = max(1, longEvery)
        var out: [TimerItem] = []
        for i in 1...rounds {
            out.append(TimerItem(name: "🍅 Focus \(i)/\(rounds)", seconds: Double(max(1, focus)) * 60))
            if i == rounds || i % every == 0 {
                out.append(TimerItem(name: "🌴 Long break", seconds: Double(max(1, long)) * 60))
            } else {
                out.append(TimerItem(name: "☕ Short break", seconds: Double(max(1, short)) * 60))
            }
        }
        return out
    }

    func start(_ newItems: [TimerItem], snooze: Bool = true) {
        items = newItems
        snoozeAllowed = snooze
        index = -1
        finishedAll = false
        advance()
    }

    private func advance() {
        index += 1
        pausedRemaining = nil
        warned = false
        waiting = false
        if isActive {
            endDate = Date().addingTimeInterval(items[index].seconds)
        } else {
            endDate = nil
            finishedAll = !items.isEmpty
        }
    }

    /// Done with the current timer: start the next one.
    func next() {
        guard isActive else { return }
        advance()
        if finishedAll { NSSound(named: "Hero")?.play() }
    }

    /// Give the current timer more time.
    func snooze(minutes: Double) {
        guard isActive else { return }
        waiting = false
        pausedRemaining = nil
        items[index].seconds = minutes * 60
        endDate = Date().addingTimeInterval(minutes * 60)
        warned = minutes * 60 <= 120
    }

    func skip() {
        guard isActive else { return }
        advance()
    }

    func togglePause() {
        guard isActive, !waiting else { return }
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
        waiting = false
    }

    /// Called a few times a second.
    func tick() {
        guard isActive, !isPaused, !waiting else { return }
        let left = remaining
        if !warned && left <= 60 && items[index].seconds > 120 {
            warned = true
            NSSound(named: "Tink")?.play()          // 1-minute warning
        }
        if left <= 0 {
            if Prefs.showOverlay {
                waiting = true                       // wait for Snooze / Done
                onTimeUp?()
            } else {
                flashUntil = Date().addingTimeInterval(4)
                advance()
                NSSound(named: isActive ? "Glass" : "Hero")?.play()
            }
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
        if Prefs.digital { drawDigital(); return }
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let size = min(bounds.width, bounds.height)
        let inset: CGFloat = 4
        let rect = NSRect(x: (bounds.width - size) / 2 + inset, y: (bounds.height - size) / 2 + inset,
                          width: size - inset * 2, height: size - inset * 2)
        let center = CGPoint(x: rect.midX, y: rect.midY)
        let r = rect.width / 2
        let now = Date()

        // Face (flashes pink when a timer finishes)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.4).cgColor)
        faceColor(now).setFill()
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
            let inner = major ? r * 0.75 : r * 0.81
            let p = NSBezierPath()
            p.move(to: CGPoint(x: center.x + sin(a) * inner, y: center.y + cos(a) * inner))
            p.line(to: CGPoint(x: center.x + sin(a) * outer, y: center.y + cos(a) * outer))
            p.lineWidth = major ? max(1.5, r * 0.035) : max(0.5, r * 0.012)
            p.lineCapStyle = .round
            NSColor(calibratedWhite: 0, alpha: major ? 0.9 : 0.45).setStroke()
            p.stroke()
        }

        // Numbers 1–12 (optional)
        if Prefs.showNumbers {
            let font = NSFont.systemFont(ofSize: max(8, r * 0.19), weight: .heavy)
            let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
            for n in 1...12 {
                let a = CGFloat(n) / 12 * 2 * .pi
                let s = NSAttributedString(string: "\(n)", attributes: attrs)
                let w = s.size().width
                let px = center.x + sin(a) * r * 0.6, py = center.y + cos(a) * r * 0.6
                s.draw(at: CGPoint(x: px - w / 2, y: py - font.capHeight / 2 + font.descender))
            }
        }

        // Timer: countdown ring around the edge + time left in a pill on the face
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
            progressColor().setStroke()
            arc.stroke()

            drawTimerPill(center: CGPoint(x: center.x, y: center.y - r * 0.3), fontSize: max(9, r * 0.18))
        }

        // The little dot: pink when timers are running, outline when idle
        drawDot(center: CGPoint(x: center.x, y: center.y + r * 0.33), radius: r * 0.055)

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

        hand(hr / 12 * 2 * .pi, r * 0.46, max(3, r * 0.08), .black)
        hand(min / 60 * 2 * .pi, r * 0.70, max(2.5, r * 0.055), .black)
        hand(sec / 60 * 2 * .pi, r * 0.80, max(1.5, r * 0.025), pink, tail: 0.18)

        let cap = r * 0.07
        pink.setFill()
        NSBezierPath(ovalIn: NSRect(x: center.x - cap, y: center.y - cap, width: cap * 2, height: cap * 2)).fill()
    }

    // MARK: Shared pieces

    private func faceColor(_ now: Date) -> NSColor {
        queue.isFlashing && Int(now.timeIntervalSinceReferenceDate * 3) % 2 == 0 ? pink : neon
    }

    private func progressColor() -> NSColor {
        queue.isPaused ? .darkGray : (queue.waiting || queue.remaining <= 60 ? .systemRed : pink)
    }

    /// Time left (or "+over" once time is up) in a rounded pill.
    private func drawTimerPill(center pc: CGPoint, fontSize: CGFloat) {
        let text = queue.waiting ? "+" + formatTime(queue.overtime)
            : (queue.isPaused ? "⏸ " : "") + formatTime(queue.remaining)
        let s = NSAttributedString(string: text, attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .heavy),
            .foregroundColor: queue.waiting ? NSColor.white : neon,
        ])
        let sz = s.size()
        let pad = fontSize * 0.4
        let pill = NSRect(x: pc.x - sz.width / 2 - pad, y: pc.y - sz.height / 2 - fontSize * 0.05,
                          width: sz.width + pad * 2, height: sz.height + fontSize * 0.1)
        (queue.waiting ? NSColor.systemRed : NSColor.black.withAlphaComponent(0.85)).setFill()
        NSBezierPath(roundedRect: pill, xRadius: pill.height / 2, yRadius: pill.height / 2).fill()
        s.draw(at: CGPoint(x: pc.x - sz.width / 2, y: pc.y - sz.height / 2))
    }

    private func drawDot(center c: CGPoint, radius: CGFloat) {
        let dot = NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        if queue.isActive {
            pink.setFill(); dot.fill()
        } else {
            dot.lineWidth = max(1, radius * 0.35)
            NSColor.black.withAlphaComponent(0.6).setStroke(); dot.stroke()
        }
    }

    // MARK: Digital look

    /// A neon rectangle: date and timer on top, big hours:minutes in the middle, progress bar at the bottom.
    private func drawDigital() {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let rect = bounds.insetBy(dx: 4, dy: 4)
        let W = rect.width, H = rect.height
        let now = Date()

        // Face + rim
        let shape = NSBezierPath(roundedRect: rect, xRadius: H * 0.2, yRadius: H * 0.2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 3, color: NSColor.black.withAlphaComponent(0.4).cgColor)
        faceColor(now).setFill()
        shape.fill()
        ctx.restoreGState()
        NSColor(calibratedWhite: 0, alpha: 0.85).setStroke()
        let rim = NSBezierPath(roundedRect: rect.insetBy(dx: 1.5, dy: 1.5), xRadius: H * 0.2 - 1.5, yRadius: H * 0.2 - 1.5)
        rim.lineWidth = 3
        rim.stroke()

        // Time pieces
        let c = Calendar.current.dateComponents([.hour, .minute, .second], from: now)
        let use24 = !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
        var h = c.hour!
        var ampm = ""
        if !use24 { ampm = h < 12 ? " AM" : " PM"; h = h % 12 == 0 ? 12 : h % 12 }
        let blink = Int(now.timeIntervalSinceReferenceDate * 2) % 2 == 0   // the colon fades in and out
        let df = DateFormatter()
        df.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let date = df.string(from: now).uppercased()

        let side = H * 0.2                       // left/right padding
        let topY = rect.maxY - H * 0.2           // centre line of the top row

        // Top row: date on the left, timer (or the little dot) on the right
        let dateFont = NSFont.systemFont(ofSize: max(7, H * 0.13), weight: .heavy)
        NSAttributedString(string: date, attributes: [.font: dateFont, .foregroundColor: NSColor.black.withAlphaComponent(0.7)])
            .draw(at: CGPoint(x: rect.minX + side, y: topY - dateFont.capHeight / 2 + dateFont.descender))
        if queue.isActive {
            let fs = max(8, H * 0.14)
            let probe = NSAttributedString(string: formatTime(queue.waiting ? queue.overtime : queue.remaining) + "+",
                                           attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: fs, weight: .heavy)])
            drawTimerPill(center: CGPoint(x: rect.maxX - side - probe.size().width / 2, y: topY), fontSize: fs)
        } else {
            drawDot(center: CGPoint(x: rect.maxX - side - H * 0.04, y: topY), radius: H * 0.045)
        }

        // Middle: big HH:MM with seconds (and AM/PM) beside it
        var size = H * 0.46
        let probe = NSAttributedString(string: "88:88", attributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: .heavy)])
        if probe.size().width > W * 0.62 { size *= W * 0.62 / probe.size().width }
        let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .heavy)
        let t = NSMutableAttributedString(string: String(format: use24 ? "%02d" : "%d", h), attributes: [.font: font, .foregroundColor: NSColor.black])
        t.append(NSAttributedString(string: ":", attributes: [.font: font, .foregroundColor: NSColor.black.withAlphaComponent(blink ? 1 : 0.25)]))
        t.append(NSAttributedString(string: String(format: "%02d", c.minute!), attributes: [.font: font, .foregroundColor: NSColor.black]))
        let smallFont = NSFont.monospacedDigitSystemFont(ofSize: max(7, size * 0.32), weight: .bold)
        let sec = NSAttributedString(string: String(format: "%02d", c.second!) + ampm,
                                     attributes: [.font: smallFont, .foregroundColor: pink])
        let gap = size * 0.12
        let total = t.size().width + gap + sec.size().width
        let midY = rect.minY + H * 0.44
        let x0 = rect.midX - total / 2
        let baseline = midY - font.capHeight / 2
        t.draw(at: CGPoint(x: x0, y: baseline + font.descender))
        sec.draw(at: CGPoint(x: x0 + t.size().width + gap, y: baseline + smallFont.descender))

        // Bottom: timer progress bar
        if queue.isActive {
            let bar = NSRect(x: rect.minX + side, y: rect.minY + H * 0.1, width: W - side * 2, height: max(3, H * 0.07))
            NSColor(calibratedWhite: 0, alpha: 0.15).setFill()
            NSBezierPath(roundedRect: bar, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
            var fill = bar
            fill.size.width = max(bar.height, bar.width * CGFloat(queue.fraction))
            progressColor().setFill()
            NSBezierPath(roundedRect: fill, xRadius: bar.height / 2, yRadius: bar.height / 2).fill()
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let m = NSMenu()
        m.addItem(NSMenuItem(title: "Timers…", action: #selector(AppDelegate.toggleTimers), keyEquivalent: ""))
        m.addItem(.separator())
        for (title, tag) in [("Analog", 0), ("Digital", 1)] {
            let item = NSMenuItem(title: title, action: #selector(AppDelegate.setStyle(_:)), keyEquivalent: "")
            item.tag = tag
            item.state = (Prefs.digital ? 1 : 0) == tag ? .on : .off
            m.addItem(item)
        }
        m.addItem(.separator())
        for (title, s) in [("Small", 130.0), ("Medium", 170.0), ("Large", 220.0), ("Extra large", 280.0)] {
            let item = NSMenuItem(title: title, action: #selector(AppDelegate.resize(_:)), keyEquivalent: "")
            item.tag = Int(s)
            m.addItem(item)
        }
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Annoying Clock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        return m
    }
}

// MARK: - Big "Time's up!" screen

final class KeyPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class TimeUpOverlay: NSObject {
    private var panel: KeyPanel?
    private var box: NSView?
    private var overLabel: NSTextField?
    private var snoozeList: [Double] = []

    var onSnooze: ((Double) -> Void)?
    var onDone: (() -> Void)?
    var onStopAll: (() -> Void)?
    var isVisible: Bool { panel != nil }

    /// Shows a window covering about 40% of the screen the mouse is on.
    func show() {
        hide()
        guard let cur = queue.current else { return }
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main!
        let vf = screen.visibleFrame
        let area = vf.width * vf.height * 0.4
        var w = (area * 1.6).squareRoot(), h = w / 1.6
        if w > vf.width * 0.92 { w = vf.width * 0.92; h = area / w }
        if h > vf.height * 0.92 { h = vf.height * 0.92; w = min(vf.width * 0.92, area / h) }

        let p = KeyPanel(contentRect: NSRect(x: vf.midX - w / 2, y: vf.midY - h / 2, width: w, height: h),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false
        p.backgroundColor = .clear
        p.hasShadow = true
        p.level = .screenSaver                     // above everything, including the clock
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        p.hidesOnDeactivate = false
        p.isReleasedWhenClosed = false

        let bg = NSView(frame: NSRect(x: 0, y: 0, width: w, height: h))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = pink.cgColor
        bg.layer?.cornerRadius = min(w, h) * 0.06
        bg.layer?.borderWidth = max(6, h * 0.025)
        bg.layer?.borderColor = neon.cgColor
        p.contentView = bg

        let u = h / 100                              // 1% of the window height
        let last = queue.upNext == nil

        let big = label("⏰ TIME'S UP!", size: u * 15, weight: .black, color: .white)
        let name = label(last ? "“\(cur.name)” is done. That was the last one 🎉" : "“\(cur.name)” is done",
                         size: u * 5.5, weight: .semibold, color: .black)
        name.preferredMaxLayoutWidth = w - u * 12
        let over = label("Over by 0:00", size: u * 4.5, weight: .medium, color: NSColor.black.withAlphaComponent(0.7))
        over.font = .monospacedDigitSystemFont(ofSize: u * 4.5, weight: .medium)
        var rows: [NSView] = [big, name, over]
        if let n = queue.upNext {
            rows.append(label("Next up: \(n.name) · \(formatTime(n.seconds))", size: u * 4.2, weight: .medium, color: .black))
        }

        let ask = label("Need more time?", size: u * 4, weight: .bold, color: .white)
        ask.isHidden = !queue.snoozeAllowed
        snoozeList = queue.snoozeAllowed ? Prefs.snoozeMinutes : []
        var btns: [NSView] = []
        for (i, m) in snoozeList.enumerated() {
            btns.append(button("+\(formatMinutes(m)) min", bg: .black, fg: neon, size: u * 4.6,
                               action: #selector(snoozeTapped(_:)), tag: i))
        }
        var nextName = queue.upNext?.name ?? ""
        if nextName.count > 28 { nextName = String(nextName.prefix(26)) + "…" }
        let doneTitle = last ? "Close ✓" : (queue.snoozeAllowed ? "Done → start next" : "Next → \(nextName)")
        btns.append(button(doneTitle, bg: neon, fg: .black, size: u * 4.6,
                           action: #selector(doneTapped), tag: 0))
        let row = NSStackView(views: btns)
        row.orientation = .horizontal
        row.spacing = u * 2.5

        let stopAll = NSButton(title: "", target: self, action: #selector(stopTapped))
        stopAll.isBordered = false
        stopAll.attributedTitle = NSAttributedString(string: last ? "" : "Stop all timers", attributes: [
            .font: NSFont.systemFont(ofSize: u * 3.2, weight: .medium),
            .foregroundColor: NSColor.white,
            .underlineStyle: NSUnderlineStyle.single.rawValue,
        ])
        stopAll.isHidden = last

        let stack = NSStackView(views: rows + [ask, row, stopAll])
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = u * 2
        stack.setCustomSpacing(u * 6, after: rows.last!)
        stack.setCustomSpacing(u * 4, after: row)
        stack.translatesAutoresizingMaskIntoConstraints = false
        bg.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.centerXAnchor.constraint(equalTo: bg.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: bg.centerYAnchor),
            stack.widthAnchor.constraint(lessThanOrEqualTo: bg.widthAnchor, constant: -u * 8),
        ])

        panel = p
        box = bg
        overLabel = over
        refresh()
        p.orderFrontRegardless()
    }

    func hide() {
        panel?.orderOut(nil)
        panel = nil
        box = nil
        overLabel = nil
    }

    /// Updates the "over by" time and pulses the border.
    func refresh() {
        overLabel?.stringValue = "Over by " + formatTime(queue.overtime)
        let on = Int(Date().timeIntervalSinceReferenceDate * 2) % 2 == 0
        box?.layer?.borderColor = (on ? neon : NSColor.white).cgColor
    }

    @objc private func snoozeTapped(_ b: NSButton) {
        guard b.tag < snoozeList.count else { return }
        onSnooze?(snoozeList[b.tag])
    }
    @objc private func doneTapped() { onDone?() }
    @objc private func stopTapped() { onStopAll?() }

    private func label(_ s: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSTextField {
        let l = NSTextField(labelWithString: s)
        l.font = .systemFont(ofSize: size, weight: weight)
        l.textColor = color
        l.alignment = .center
        l.lineBreakMode = .byTruncatingTail
        l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return l
    }

    private func button(_ title: String, bg: NSColor, fg: NSColor, size: CGFloat, action: Selector, tag: Int) -> NSButton {
        let b = NSButton(title: title, target: self, action: action)
        b.isBordered = false
        b.wantsLayer = true
        b.layer?.backgroundColor = bg.cgColor
        b.layer?.cornerRadius = size * 1.1
        let t = NSAttributedString(string: title, attributes: [
            .font: NSFont.systemFont(ofSize: size, weight: .bold), .foregroundColor: fg,
        ])
        b.attributedTitle = t
        b.tag = tag
        b.translatesAutoresizingMaskIntoConstraints = false
        b.widthAnchor.constraint(equalToConstant: t.size().width + size * 2.4).isActive = true
        b.heightAnchor.constraint(equalToConstant: size * 2.2).isActive = true
        return b
    }
}

// MARK: - Timers panel

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

final class TimerPanel: NSObject, NSWindowDelegate {
    let panel: NSPanel
    private let tabs = NSSegmentedControl(labels: ["My list", "Pomodoro", "Settings"],
                                          trackingMode: .selectOne, target: nil, action: nil)
    private let listView = FlippedView(), pomoView = FlippedView(), settingsView = FlippedView()
    private var textView: NSTextView!
    private var pomoFields: [(key: String, field: NSTextField)] = []
    private let pomoPreview = NSTextField(wrappingLabelWithString: "")
    private var overlayBox: NSButton!, ringBox: NSButton!, numbersBox: NSButton!
    private let styleSeg = NSSegmentedControl(labels: ["Analog", "Digital"], trackingMode: .selectOne, target: nil, action: nil)
    private let snoozeField = NSTextField(string: "")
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

    private let W: CGFloat = 360, H: CGFloat = 440

    override init() {
        panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: W, height: H),
                        styleMask: [.titled, .closable, .utilityWindow, .hudWindow],
                        backing: .buffered, defer: false)
        panel.title = "Annoying Clock — Timers"
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.appearance = NSAppearance(named: .darkAqua)
        super.init()
        panel.delegate = self
        build()
    }

    private func build() {
        let content = panel.contentView!

        tabs.frame = NSRect(x: 12, y: H - 40, width: W - 24, height: 26)
        tabs.segmentDistribution = .fillEqually
        tabs.target = self
        tabs.action = #selector(tabChanged)
        tabs.selectedSegment = Prefs.d.integer(forKey: "mode")
        content.addSubview(tabs)

        let area = NSRect(x: 12, y: 124, width: W - 24, height: H - 52 - 124)
        let AW = area.width, AH = area.height
        for v in [listView, pomoView, settingsView] { v.frame = area; content.addSubview(v) }

        // My list
        let hint = small("One timer per line, minutes at the end (e.g. “Card game 40”).\nYou can paste rows straight from a table.")
        hint.frame = NSRect(x: 0, y: 0, width: AW, height: 32)
        listView.addSubview(hint)
        let scroll = NSTextView.scrollableTextView()
        scroll.frame = NSRect(x: 0, y: 38, width: AW, height: AH - 38)
        scroll.borderType = .bezelBorder
        textView = (scroll.documentView as! NSTextView)
        textView.isRichText = false
        textView.font = .monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.string = Prefs.d.string(forKey: "queueText") ?? TimerPanel.defaultText
        listView.addSubview(scroll)

        // Pomodoro
        let rows: [(String, String, String)] = [
            ("🍅 Focus", "pomoFocus", "min"), ("☕ Short break", "pomoShort", "min"),
            ("🌴 Long break", "pomoLong", "min"), ("Focus rounds", "pomoRounds", ""),
            ("Long break after every", "pomoLongEvery", "rounds"),
        ]
        for (i, (title, key, unit)) in rows.enumerated() {
            let y = CGFloat(4 + i * 34)
            let l = NSTextField(labelWithString: title)
            l.frame = NSRect(x: 0, y: y + 3, width: 170, height: 20)
            pomoView.addSubview(l)
            let f = numberField(Prefs.d.integer(forKey: key))
            f.frame = NSRect(x: 176, y: y, width: 60, height: 24)
            pomoView.addSubview(f)
            pomoFields.append((key, f))
            let u = NSTextField(labelWithString: unit)
            u.textColor = .secondaryLabelColor
            u.frame = NSRect(x: 242, y: y + 3, width: 80, height: 20)
            pomoView.addSubview(u)
        }
        pomoPreview.frame = NSRect(x: 0, y: 184, width: AW, height: AH - 184)
        pomoPreview.font = .systemFont(ofSize: 12)
        pomoPreview.textColor = .secondaryLabelColor
        pomoView.addSubview(pomoPreview)

        // Settings
        overlayBox = checkbox("Show the big “Time's up!” screen", "showOverlay")
        overlayBox.frame = NSRect(x: 0, y: 4, width: AW, height: 22)
        settingsView.addSubview(overlayBox)
        let n1 = small("When it's off you only hear a chime, and the next timer starts by itself.")
        n1.frame = NSRect(x: 20, y: 26, width: AW - 20, height: 30)
        settingsView.addSubview(n1)
        ringBox = checkbox("Keep ringing until I click a button", "repeatAlarm")
        ringBox.frame = NSRect(x: 0, y: 62, width: AW, height: 22)
        settingsView.addSubview(ringBox)
        numbersBox = checkbox("Show numbers 1–12 on the analog clock", "showNumbers")
        numbersBox.frame = NSRect(x: 0, y: 94, width: AW, height: 22)
        settingsView.addSubview(numbersBox)
        let sl = NSTextField(labelWithString: "Pomodoro snooze buttons (minutes, up to 4):")
        sl.frame = NSRect(x: 0, y: 134, width: AW, height: 20)
        settingsView.addSubview(sl)
        snoozeField.stringValue = Prefs.d.string(forKey: "snoozeOptions") ?? "5, 10, 15"
        snoozeField.frame = NSRect(x: 0, y: 158, width: 160, height: 24)
        snoozeField.target = self
        snoozeField.action = #selector(saveSettings)
        (snoozeField.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
        settingsView.addSubview(snoozeField)
        let n2 = small("Example: 1, 5, 10")
        n2.frame = NSRect(x: 168, y: 162, width: AW - 168, height: 20)
        settingsView.addSubview(n2)
        let stl = NSTextField(labelWithString: "Clock style:")
        stl.frame = NSRect(x: 0, y: 205, width: 90, height: 20)
        settingsView.addSubview(stl)
        styleSeg.frame = NSRect(x: 92, y: 202, width: 180, height: 24)
        styleSeg.segmentDistribution = .fillEqually
        styleSeg.selectedSegment = Prefs.digital ? 1 : 0
        styleSeg.target = self
        styleSeg.action = #selector(saveSettings)
        settingsView.addSubview(styleSeg)

        // Status + buttons
        status.frame = NSRect(x: 12, y: 52, width: W - 24, height: 66)
        status.font = .systemFont(ofSize: 12)
        content.addSubview(status)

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
        showTab()
        refresh()
    }

    private func small(_ s: String) -> NSTextField {
        let l = NSTextField(wrappingLabelWithString: s)
        l.font = .systemFont(ofSize: 11)
        l.textColor = .secondaryLabelColor
        return l
    }

    private func numberField(_ value: Int) -> NSTextField {
        let f = NSTextField(string: "\(value)")
        let fmt = NumberFormatter()
        fmt.allowsFloats = false
        fmt.minimum = 1
        fmt.maximum = 600
        f.formatter = fmt
        f.alignment = .right
        f.target = self
        f.action = #selector(saveSettings)
        (f.cell as? NSTextFieldCell)?.sendsActionOnEndEditing = true
        return f
    }

    private func checkbox(_ title: String, _ key: String) -> NSButton {
        let b = NSButton(checkboxWithTitle: title, target: self, action: #selector(saveSettings))
        b.state = Prefs.d.bool(forKey: key) ? .on : .off
        return b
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
        if tabs.selectedSegment == 0 { panel.makeFirstResponder(textView) }
    }

    func hide() {
        saveSettings()
        panel.orderOut(nil)
    }

    func windowWillClose(_ notification: Notification) { saveSettings() }

    @objc private func tabChanged() {
        if tabs.selectedSegment < 2 { Prefs.d.set(tabs.selectedSegment, forKey: "mode") }
        showTab()
        refresh()
    }

    private func showTab() {
        let s = tabs.selectedSegment
        listView.isHidden = s != 0
        pomoView.isHidden = s != 1
        settingsView.isHidden = s != 2
    }

    @objc private func saveSettings() {
        for (key, f) in pomoFields { Prefs.d.set(max(1, f.integerValue), forKey: key) }
        Prefs.d.set(overlayBox.state == .on, forKey: "showOverlay")
        Prefs.d.set(ringBox.state == .on, forKey: "repeatAlarm")
        Prefs.d.set(numbersBox.state == .on, forKey: "showNumbers")
        Prefs.d.set(styleSeg.selectedSegment == 1, forKey: "digital")
        Prefs.d.set(snoozeField.stringValue, forKey: "snoozeOptions")
        Prefs.d.set(textView.string, forKey: "queueText")
    }

    /// 0 = my list, 1 = Pomodoro. On the Settings tab, use whichever was picked last.
    private var mode: Int { tabs.selectedSegment == 2 ? Prefs.d.integer(forKey: "mode") : tabs.selectedSegment }

    private func pomodoroItems() -> [TimerItem] {
        func v(_ k: String) -> Int { max(1, pomoFields.first { $0.key == k }?.field.integerValue ?? 1) }
        return TimerQueue.pomodoro(focus: v("pomoFocus"), short: v("pomoShort"), long: v("pomoLong"),
                                   rounds: v("pomoRounds"), longEvery: v("pomoLongEvery"))
    }

    private func plannedItems() -> [TimerItem] {
        mode == 1 ? pomodoroItems() : TimerQueue.parse(textView.string)
    }

    @objc private func start() {
        saveSettings()
        let items = plannedItems()
        if items.isEmpty { NSSound.beep(); return }
        queue.start(items, snooze: mode == 1)
        refresh()
    }
    @objc private func pause() { queue.togglePause(); refresh() }
    @objc private func skip() { queue.skip(); refresh() }
    @objc private func stop() { queue.stop(); refresh() }

    func refresh() {
        // Keep the style switch in step with the right-click / menu bar choice
        let style = Prefs.digital ? 1 : 0
        if styleSeg.selectedSegment != style { styleSeg.selectedSegment = style }
        if !pomoView.isHidden {
            let items = pomodoroItems()
            let total = items.reduce(0) { $0 + $1.seconds }
            let focus = items.filter { $0.name.hasPrefix("🍅") }.count
            let shorts = items.filter { $0.name.hasPrefix("☕") }.count
            let longs = items.filter { $0.name.hasPrefix("🌴") }.count
            pomoPreview.stringValue = "Plan: \(focus) × focus, \(shorts) × short break, \(longs) × long break.\n"
                + "Total \(formatTime(total)). Press Start to begin."
        }

        if let c = queue.current {
            var s: String
            if queue.waiting {
                s = "⏰ Time's up (\(queue.index + 1)/\(queue.items.count)): \(c.name)\nOver by \(formatTime(queue.overtime))"
            } else {
                s = "\(queue.isPaused ? "⏸ Paused" : "▶ Now") (\(queue.index + 1)/\(queue.items.count)): \(c.name)\n"
                s += "\(formatTime(queue.remaining)) left"
            }
            if let n = queue.upNext { s += "\nNext: \(n.name) (\(formatTime(n.seconds)))" } else { s += "\nThis is the last one." }
            status.stringValue = s
        } else if queue.finishedAll {
            status.stringValue = "✅ All timers done!"
        } else {
            let items = plannedItems()
            let total = items.reduce(0) { $0 + $1.seconds }
            let what = mode == 1 ? "Pomodoro" : "My list"
            status.stringValue = "Not running. \(what): \(items.count) timer(s), \(formatTime(total)) in total.\nPress Start to run them in order."
        }
        startBtn.title = queue.isActive ? "Restart" : "Start"
        pauseBtn.title = queue.isPaused ? "Resume" : "Pause"
        pauseBtn.isEnabled = queue.isActive && !queue.waiting
        skipBtn.isEnabled = queue.isActive
        stopBtn.isEnabled = queue.isActive || queue.finishedAll
    }
}

// MARK: - App

final class AppDelegate: NSObject, NSApplicationDelegate {
    var window: NSPanel!
    var timers: TimerPanel!
    let overlay = TimeUpOverlay()
    var ticker: Timer?
    private var lastRing = Date.distantPast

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
        let size = clockSize()
        shownDigital = Prefs.digital
        let screen = NSScreen.main!.visibleFrame
        var origin = CGPoint(x: screen.maxX - size.width - 20, y: screen.maxY - size.height - 20)
        if let saved = defaults.string(forKey: "origin") {
            let p = NSPointFromString(saved)
            // Only reuse the saved spot if it's still on a connected screen
            let r = NSRect(origin: p, size: size)
            if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r) }) { origin = p }
        }

        window = NSPanel(contentRect: NSRect(origin: origin, size: size),
                         styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.level = .statusBar                       // above normal + floating windows
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        window.hidesOnDeactivate = false
        let view = ClockView(frame: NSRect(origin: .zero, size: size))
        view.onClick = { [weak self] in self?.toggleTimers() }
        window.contentView = view
        window.orderFrontRegardless()

        timers = TimerPanel()

        NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: window, queue: .main) { [weak self] _ in
            guard let self else { return }
            UserDefaults.standard.set(NSStringFromPoint(self.window.frame.origin), forKey: "origin")
        }

        // Time's up → big screen; the buttons snooze, move on, or stop everything
        queue.onTimeUp = { [weak self] in self?.timeUp() }
        overlay.onSnooze = { [weak self] m in queue.snooze(minutes: m); self?.afterOverlay() }
        overlay.onDone = { [weak self] in queue.next(); self?.afterOverlay() }
        overlay.onStopAll = { [weak self] in queue.stop(); self?.afterOverlay() }

        setupStatusItem()

        ticker = Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { [weak self] _ in
            self?.tick()
        }
        RunLoop.main.add(ticker!, forMode: .common)
    }

    private func tick() {
        queue.tick()
        if queue.waiting {
            if overlay.isVisible { overlay.refresh() }
            if Prefs.repeatAlarm && Date().timeIntervalSince(lastRing) >= 3 { ring() }
        } else if overlay.isVisible {
            overlay.hide()
        }
        if timers.isVisible { timers.refresh() }
        updateStatusTitle()
        syncStyleMenu()
        if Prefs.digital != shownDigital { applyFrame() }
    }

    private func ring() {
        lastRing = Date()
        NSSound(named: "Glass")?.play()
    }

    private func timeUp() {
        ring()
        overlay.show()
    }

    private func afterOverlay() {
        overlay.hide()
        timers.refresh()
    }

    // MARK: Menu bar icon

    var statusItem: NSStatusItem!
    private var hideItem: NSMenuItem!
    private var styleItems: [NSMenuItem] = []

    /// Analog (tag 0) or digital (tag 1) clock face.
    @objc func setStyle(_ sender: NSMenuItem) {
        Prefs.d.set(sender.tag == 1, forKey: "digital")
        syncStyleMenu()
        applyFrame()
    }

    private func syncStyleMenu() {
        for i in styleItems { i.state = (Prefs.digital ? 1 : 0) == i.tag ? .on : .off }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let b = statusItem.button {
            b.image = NSImage(systemSymbolName: "timer", accessibilityDescription: "Annoying Clock")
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
        for (title, tag) in [("Analog Clock", 0), ("Digital Clock", 1)] {
            let i = add(title, #selector(setStyle(_:)))
            i.tag = tag
            styleItems.append(i)
        }
        syncStyleMenu()
        m.addItem(.separator())
        m.addItem(NSMenuItem(title: "Quit Annoying Clock", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem.menu = m
    }

    /// Shows the time left next to the menu bar icon while a timer runs.
    private func updateStatusTitle() {
        guard let b = statusItem?.button else { return }
        let t = queue.waiting ? " ⏰ +" + formatTime(queue.overtime)
            : (queue.isActive ? " " + formatTime(queue.remaining) : "")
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
        let f = window.frame
        window.setFrameOrigin(NSPoint(x: screen.maxX - f.width - 20, y: screen.maxY - f.height - 20))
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
        if queue.waiting && !overlay.isVisible { overlay.show(); return }
        if timers.isVisible { timers.hide() } else { timers.show(near: window.frame) }
    }

    @objc func resize(_ sender: NSMenuItem) {
        UserDefaults.standard.set(Double(sender.tag), forKey: "size")
        applyFrame()
    }

    /// Round clock: size × size. Digital clock: a wider, shorter rectangle.
    private func clockSize() -> CGSize {
        let s = CGFloat(Prefs.d.double(forKey: "size"))
        return Prefs.digital ? CGSize(width: (s * 1.55).rounded(), height: (s * 0.72).rounded()) : CGSize(width: s, height: s)
    }
    private var shownDigital = false

    /// Resizes the clock window for the current size and style, keeping its top-left corner in place.
    private func applyFrame() {
        shownDigital = Prefs.digital
        let size = clockSize()
        var f = window.frame
        f.origin.y += f.height - size.height
        f.size = size
        window.setFrame(f, display: true)
    }
}

Prefs.register()
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)   // no Dock icon
app.run()
