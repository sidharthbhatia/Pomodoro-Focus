// Menu bar UI and the once-a-second loop.
import AppKit
import UserNotifications

let supportDir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("PomodoroFocus")
let configFile = supportDir.appendingPathComponent("config.json")
/// Session log. Override with: defaults write local.pomodorofocus logPath "/path/sessions.jsonl"
let logFile: URL = {
    if let p = UserDefaults.standard.string(forKey: "logPath"), !p.isEmpty {
        return URL(fileURLWithPath: (p as NSString).expandingTildeInPath)
    }
    return supportDir.appendingPathComponent("sessions.jsonl")
}()

/// Writes the defaults on first run; never overwrites an existing (even broken) file.
func loadConfig() -> (Config, String?) {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    if !FileManager.default.fileExists(atPath: configFile.path) {
        try? FileManager.default.createDirectory(at: supportDir, withIntermediateDirectories: true)
        try? enc.encode(Config()).write(to: configFile, options: .atomic)
        return (Config(), nil)
    }
    do {
        return (try JSONDecoder().decode(Config.self, from: Data(contentsOf: configFile)), nil)
    } catch {
        return (Config(), "config.json is invalid, using defaults")
    }
}

func clock(_ seconds: Double) -> String {
    let s = Int(seconds.rounded(.up))
    return String(format: "%d:%02d", s / 60, s % 60)
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate, UNUserNotificationCenterDelegate {
    private var statusItem: NSStatusItem!
    private let monitor = Monitor()
    private var config = Config()
    private var configWarning: String?
    private var session: Session?
    private var timer: Timer?
    private var activity: NSObjectProtocol?
    private var lastTick = 0.0
    private var ticks = 0
    private var locked = false
    private var asleep = false

    private let camera = CameraCheck()
    private var absentSince: Double?
    private var lastFace = 0.0
    private var looking = false
    private var cameraNote: String?
    private var cameraWarning: String?

    private var screen: Screen?
    private var verdict: Verdict?
    private var cache: [String: Verdict] = [:]
    private var allowed: Set<String> = []
    private var pending: Set<String> = []
    private var retryAfter: [String: Date] = [:]
    private var claudeCalls = 0
    private var claudeError: String?
    private var banner: NSPanel?
    private var dialogOpen = false

    func applicationDidFinishLaunching(_ note: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        statusItem.menu = menu
        installEditMenu()
        render()

        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.requestAuthorization(options: [.alert, .sound]) { _, _ in }

        let dist = DistributedNotificationCenter.default()
        dist.addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { [weak self] _ in self?.locked = true }
        dist.addObserver(forName: .init("com.apple.screenIsUnlocked"), object: nil, queue: .main) { [weak self] _ in
            self?.locked = false
            self?.absentSince = nil // Touch ID unlocks without any key or pointer input
        }
        let ws = NSWorkspace.shared.notificationCenter
        ws.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = true }
        ws.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = false }

        monitor.requestAccessibility()
        // Ask now, not while nobody is there to answer.
        if (loadConfig().0.awayAfterSeconds ?? 120) > 0 { CameraCheck.requestAccess() }
        RunLoop.main.perform { self.newSession() } // a modal must not block the main queue
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if session == nil { newSession() }
        return false
    }

    func applicationWillTerminate(_ note: Notification) { endSession() }

    /// Without a main menu, Cmd+C/V/A do nothing in the dialog's text fields.
    private func installEditMenu() {
        let main = NSMenu(), item = NSMenuItem(), edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        item.submenu = edit
        main.addItem(item)
        NSApp.mainMenu = main
    }

    // MARK: Session

    @objc func newSession() {
        if dialogOpen { return }
        dialogOpen = true
        defer { dialogOpen = false }
        let defaults = UserDefaults.standard

        let minutes = NSComboBox(frame: NSRect(x: 80, y: 36, width: 90, height: 26))
        minutes.addItems(withObjectValues: ["15", "25", "45", "50", "60", "90"])
        minutes.stringValue = defaults.string(forKey: "minutes") ?? "25"
        let task = NSTextField(frame: NSRect(x: 80, y: 2, width: 260, height: 24))
        task.placeholderString = "e.g. STM32 USART driver"
        task.stringValue = defaults.string(forKey: "task") ?? ""
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 340, height: 66))
        for (text, y) in [("Minutes", 40.0), ("Task", 5.0)] {
            let label = NSTextField(labelWithString: text)
            label.frame = NSRect(x: 0, y: y, width: 75, height: 18)
            view.addSubview(label)
        }
        view.addSubview(minutes)
        view.addSubview(task)

        let alert = NSAlert()
        alert.messageText = "New focus session"
        alert.accessoryView = view
        alert.addButton(withTitle: "Start")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = task

        NSApp.activate(ignoringOtherApps: true)
        while alert.runModal() == .alertFirstButtonReturn {
            let name = task.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            if let m = Double(minutes.stringValue), m > 0, m <= 480, !name.isEmpty {
                defaults.set(minutes.stringValue, forKey: "minutes")
                defaults.set(name, forKey: "task")
                start(task: name, minutes: m)
                NSApp.hide(nil)
                return
            }
            alert.informativeText = "Enter minutes (1 to 480) and what you are working on."
        }
        NSApp.hide(nil)
    }

    private func start(task: String, minutes: Double) {
        endSession()
        (config, configWarning) = loadConfig()
        cache = [:]; allowed = []; pending = []; retryAfter = [:]
        claudeCalls = 0; claudeError = nil; screen = nil; verdict = nil; ticks = 0
        session = Session(task: task, minutes: minutes)
        absentSince = nil; looking = false; cameraNote = nil; cameraWarning = nil
        lastFace = ProcessInfo.processInfo.systemUptime
        lastTick = ProcessInfo.processInfo.systemUptime
        activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Focus session")
        let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        render()
    }

    @objc func endSession() {
        timer?.invalidate(); timer = nil
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
        hideBanner()
        if let s = session, s.focused >= 60 || !s.distractions.isEmpty {
            do { try appendRecord(record(s, claudeCalls: claudeCalls), to: logFile) }
            catch { notify("Session not saved", error.localizedDescription) }
        }
        if session != nil { UserDefaults.standard.set(claudeCalls, forKey: "lastClaudeCalls") }
        session = nil
        render()
    }

    private func tick() {
        guard var s = session else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let dt = min(now - lastTick, 2) // time spent asleep is not focus time
        lastTick = now
        ticks += 1

        let idle = inputIdleSeconds()
        if let since = absentSince, idle < now - since {
            absentSince = nil
            lastFace = now
        }
        let screenOff = locked || asleep
            || NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.loginwindow"
        let away = screenOff || absentSince != nil
        if !away && s.phase != .manual {
            if ticks % 2 == 1 {
                // This app in front (its own dialogs) keeps the previous reading.
                if let current = monitor.currentScreen() { screen = current }
            }
            verdict = screen.map { judge($0, task: s.task) }
        }

        let event = s.tick(dt: dt, verdict: verdict, screen: screen, away: away, grace: config.graceSeconds)
        let quiet = min(idle, now - lastFace)
        if !away { s.seen(ago: quiet) }
        session = s
        let limit = config.awayAfterSeconds ?? 120
        if limit > 0 && quiet >= limit && !away && !looking && s.phase != .manual && s.phase != .finished {
            checkPresence()
        }
        switch event {
        case .paused:
            if absentSince != nil {
                notify("Nobody at the screen: timer paused", "Touch the keyboard or trackpad to resume.")
                NSSound(named: "Basso")?.play()
                hideBanner()
            } else if s.phase == .distracted, let d = s.distractions.last {
                let what = screen?.label ?? d.app
                notify("Distraction: timer paused", "\(what). \(d.reason)")
                NSSound(named: "Basso")?.play()
                showBanner("Paused: \(what)", detail: d.reason)
            }
        case .resumed:
            hideBanner()
            notify("Back on task", "\(clock(s.remaining)) left")
            NSSound(named: "Pop")?.play()
        case .finished:
            finish(s)
            return
        case .none:
            break
        }
        render()
    }

    private func checkPresence() {
        looking = true
        let started = session?.started
        camera.look { result in
            guard let s = self.session, s.started == started else { return }
            self.looking = false
            let now = ProcessInfo.processInfo.systemUptime
            let at = DateFormatter.localizedString(from: Date(), dateStyle: .none, timeStyle: .short)
            self.cameraWarning = nil
            switch result {
            case .present:
                self.lastFace = now
                self.session?.seen(ago: 0)
                self.cameraNote = "Camera: face seen at \(at)"
            case .absent:
                // Input during the check means someone is there after all.
                guard inputIdleSeconds() >= (self.config.awayAfterSeconds ?? 120), s.phase != .manual else { return }
                self.session?.leftDesk()
                self.absentSince = now
                self.cameraNote = "Camera: nobody seen at \(at)"
            case .unavailable(let why):
                // Never pause on a camera fault; try again after another quiet spell.
                self.lastFace = now
                self.cameraWarning = why
            }
        }
    }

    private func judge(_ screen: Screen, task: String) -> Verdict {
        let key = screen.key
        if allowed.contains(key) { return .ok("allowed by you") }
        if let v = localVerdict(screen, config) { return v }
        if let v = cache[key] { return v }
        if pending.contains(key) { return .unknown("asking Claude…") }
        if let until = retryAfter[key], until > Date() { return .unknown("not checked") }
        if claudeCalls >= config.maxClaudeCallsPerSession {
            claudeError = "Claude call limit reached; new screens are not checked"
            return .unknown("not checked")
        }
        if pending.count >= 2 { return .unknown("waiting for Claude…") }

        pending.insert(key)
        claudeCalls += 1
        let config = self.config
        let started = session?.started
        DispatchQueue.global(qos: .userInitiated).async {
            let result = askClaude(task: task, screen: screen, config: config)
            DispatchQueue.main.async {
                // Ignore answers that belong to an earlier session.
                guard self.session?.started == started else { return }
                self.pending.remove(key)
                if case .unknown(let why) = result {
                    if self.claudeError == nil { self.notify("Claude check not working", "\(why). Only the local lists apply for now.") }
                    self.claudeError = why
                    self.retryAfter[key] = Date().addingTimeInterval(60)
                } else {
                    self.claudeError = nil
                    self.cache[key] = result
                }
            }
        }
        return .unknown("asking Claude…")
    }

    private func finish(_ s: Session) {
        let count = s.distractions.count
        let summary = "\(Int(s.planned / 60)) min on “\(s.task)”. \(count) distraction\(count == 1 ? "" : "s")."
        endSession()
        notify("Time is up", summary)
        NSSound(named: "Glass")?.play()
        let chime = Timer(timeInterval: 3, repeats: true) { _ in NSSound(named: "Glass")?.play() }
        RunLoop.main.add(chime, forMode: .common)
        // Leave the timer callback before opening a modal alert.
        RunLoop.main.perform {
            let alert = NSAlert()
            alert.messageText = "Time is up"
            alert.informativeText = summary
            alert.addButton(withTitle: "Done")
            alert.addButton(withTitle: "New session")
            NSApp.activate(ignoringOtherApps: true)
            alert.window.level = .floating
            let response = alert.runModal()
            chime.invalidate()
            if response == .alertSecondButtonReturn { self.newSession() } else { NSApp.hide(nil) }
        }
    }

    @objc func togglePause() {
        session?.togglePause()
        hideBanner()
        render()
    }

    @objc func allowCurrent() {
        guard let screen else { return }
        allowed.insert(screen.key)
        verdict = .ok("allowed by you")
        session?.allowCurrent()
        hideBanner()
        render()
    }

    @objc func openConfig() {
        _ = loadConfig()
        NSWorkspace.shared.open([configFile], withApplicationAt: URL(fileURLWithPath: "/System/Applications/TextEdit.app"),
                                configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: Display

    private func render() {
        guard let button = statusItem?.button else { return }
        // The clock while idle or running; a symbol takes its place when the timer is paused.
        var symbol: String?
        switch session?.phase {
        case .distracted: symbol = "⚠️"
        case .away, .manual: symbol = "⏸"
        case .running, .finished, nil: break
        }
        button.image = symbol == nil ? menuClockIcon : nil
        button.imagePosition = session == nil ? .imageOnly : .imageLeading
        let time = session.map { clock($0.remaining) } ?? ""
        button.title = symbol.map { "\($0) \(time)" } ?? (time.isEmpty ? "" : " \(time)")
        if symbol != nil { button.imagePosition = .noImage }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func info(_ text: String) {
            let item = NSMenuItem(title: String(text.prefix(80)), action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        func action(_ text: String, _ selector: Selector) {
            let item = NSMenuItem(title: text, action: selector, keyEquivalent: "")
            item.target = self
            menu.addItem(item)
        }
        if let s = session {
            info("Task: \(s.task)")
            if let screen {
                info("Seeing: \(screen.label)")
                switch verdict {
                case .ok(let r): info("On task. \(r)")
                case .distraction(let r): info("Distraction. \(r)")
                case .unknown(let r): info("Not judged: \(r)")
                case nil: break
                }
            }
            if absentSince != nil { info("Paused: nobody at the screen") }
            if let cameraNote { info(cameraNote) }
            info("Claude calls this session: \(claudeCalls)")
            menu.addItem(.separator())
            action(s.phase == .manual ? "Resume" : "Pause", #selector(togglePause))
            if case .distraction = verdict { action("Not a distraction: allow this screen", #selector(allowCurrent)) }
            action("End session", #selector(endSession))
        } else {
            if let calls = UserDefaults.standard.object(forKey: "lastClaudeCalls") as? Int {
                info("Claude calls last session: \(calls)")
            }
            action("New session…", #selector(newSession))
        }
        let warnings = [monitor.warning, cameraWarning, claudeError, configWarning].compactMap { $0 }
        if !warnings.isEmpty {
            menu.addItem(.separator())
            warnings.forEach { info("⚠️ \($0)") }
        }
        menu.addItem(.separator())
        action("Edit rules…", #selector(openConfig))
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    /// A non-activating panel: clicking it leaves the judged window in front.
    private func showBanner(_ title: String, detail: String) {
        hideBanner()
        let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 100),
                            styleMask: [.titled, .nonactivatingPanel, .hudWindow, .utilityWindow], backing: .buffered, defer: false)
        panel.title = "Pomodoro Focus"
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.canHide = false // the app hides itself after its dialogs
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let head = NSTextField(labelWithString: title)
        head.font = .boldSystemFont(ofSize: 13)
        head.lineBreakMode = .byTruncatingTail
        head.frame = NSRect(x: 14, y: 68, width: 332, height: 18)
        let sub = NSTextField(labelWithString: detail)
        sub.lineBreakMode = .byTruncatingTail
        sub.frame = NSRect(x: 14, y: 46, width: 332, height: 18)
        let button = NSButton(title: "Not a distraction", target: self, action: #selector(allowCurrent))
        button.frame = NSRect(x: 10, y: 8, width: 160, height: 30)
        [head, sub, button].forEach { panel.contentView?.addSubview($0) }
        if let area = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: area.maxX - 376, y: area.maxY - 12))
        }
        panel.orderFrontRegardless()
        banner = panel
    }

    private func hideBanner() {
        banner?.close()
        banner = nil
    }

    private func notify(_ title: String, _ body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }
}

// `--classify <task> <app> <title> [url]` judges one screen and exits, for checking the rules from a terminal.
let args = CommandLine.arguments
if args.count >= 5 && args[1] == "--classify" {
    let (config, _) = loadConfig()
    let s = Screen(app: args[3], bundleID: "", title: args[4], url: args.count > 5 ? args[5] : "")
    let began = Date()
    let v = localVerdict(s, config) ?? askClaude(task: args[2], screen: s, config: config)
    print("\(v)  [\(String(format: "%.1f", Date().timeIntervalSince(began)))s]")
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
