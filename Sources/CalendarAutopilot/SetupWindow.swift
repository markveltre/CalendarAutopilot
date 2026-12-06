import AppKit
import ServiceManagement
import SwiftUI

/// First-run setup: Claude Code → sign in → which calendar app → pick calendars → done.
final class SetupModel: ObservableObject {
    enum Step { case welcome, installClaude, signIn, which, loading, choose, done, problem }

    struct Row: Identifiable {
        let id: String
        var name: String
        var include: Bool
        var purpose: String
    }

    @Published var step: Step = .welcome
    @Published var busy = false
    @Published var status = ""
    @Published var problem = ""
    @Published var problemAction = ""   // "settings" | "connectors" | ""
    @Published var backend = "apple"
    @Published var name = NSFullUserName().split(separator: " ").first.map(String.init) ?? ""
    @Published var rows: [Row] = []
    @Published var defaultName = ""
    @Published var openAtLogin = true
    @Published var phoneText = ""
    var claude: String? { Claude.binary(Config.load()?.claude) }
    private var polling: Timer?
    var retry: () -> Void = {}
    var onFinish: (() -> Void)?

    init() {
        if let cfg = Config.load() { backend = cfg.backend; name = cfg.name }
    }

    func start() {
        busy = true; status = "Checking for Claude Code…"
        DispatchQueue.global().async {
            let bin = Claude.binary()
            let (_, plan) = bin == nil ? (false, false) : Claude.authStatus(claude: bin)
            DispatchQueue.main.async {
                self.busy = false; self.status = ""
                self.step = bin == nil ? .installClaude : (plan ? .which : .signIn)
            }
        }
    }

    func installClaude() {
        busy = true; status = "Downloading Claude Code from Anthropic (about a minute)…"
        DispatchQueue.global().async {
            let (code, _, err) = Claude.shell("/bin/bash", ["-c", "curl -fsSL https://claude.ai/install.sh | bash"], timeout: 600)
            DispatchQueue.main.async {
                self.busy = false; self.status = ""
                if Claude.binary() != nil { self.step = .signIn; self.checkSignedIn(auto: true) }
                else { self.fail("Claude Code didn't install (\(code)). Check your internet connection and try again.\n\n\(err.suffix(300))", retry: self.installClaude) }
            }
        }
    }

    /// Opens Terminal just for Claude's sign-in, then waits for it to finish.
    func signIn() {
        guard let bin = claude else { step = .installClaude; return }
        let script = FileManager.default.temporaryDirectory.appendingPathComponent("Sign in to Claude.command")
        let text = """
        #!/bin/zsh
        clear
        echo "Signing in to Claude for Calendar Autopilot. Your browser will open."
        echo
        "\(bin)" auth login --claudeai
        echo
        echo "Done. You can close this window and go back to Calendar Autopilot."
        """
        try? text.write(to: script, atomically: true, encoding: .utf8)
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
        NSWorkspace.shared.open(script)
        busy = true; status = "Waiting for you to sign in…"
        polling?.invalidate()
        polling = Timer.scheduledTimer(withTimeInterval: 2.5, repeats: true) { [weak self] _ in self?.checkSignedIn(auto: false) }
    }

    func checkSignedIn(auto: Bool) {
        DispatchQueue.global().async {
            let (_, plan) = Claude.authStatus(claude: self.claude)
            DispatchQueue.main.async {
                if plan {
                    self.polling?.invalidate(); self.busy = false; self.status = ""
                    self.step = .which
                    NSApp.activate(ignoringOtherApps: true)
                } else if auto { self.status = "" }
            }
        }
    }

    func loadCalendars() {
        step = .loading; busy = true
        let backend = self.backend, bin = claude
        status = backend == "apple" ? "Reading your Apple calendars…" : "Looking up your Google calendars through Claude (about 20 seconds)…"
        DispatchQueue.global().async {
            do {
                var list: [Engine.Candidate]
                if backend == "apple" {
                    guard AppleCalendar.requestAccess() else {
                        throw CAError("Calendar Autopilot doesn't have access to your calendars yet.\n\nOpen System Settings → Privacy & Security → Calendars, set Calendar Autopilot to Full Access, then click Try again.")
                    }
                    list = Engine.appleCalendars()
                    if list.isEmpty { throw CAError("Couldn't find any calendars you can add events to. Open the Calendar app, make sure your calendars show up there, then click Try again.") }
                    DispatchQueue.main.async { self.status = "Claude is guessing what each calendar is for…" }
                    let guesses = Engine.suggest(list.map(\.name), claude: bin)
                    for i in list.indices { if let g = guesses[list[i].name] { list[i].purpose = g.0; list[i].skip = g.1 } }
                } else {
                    do { list = try Engine.googleCalendars(claude: bin) } catch {
                        throw CAError("Claude couldn't see your Google Calendar.\n\nConnect it once: on claude.ai go to Settings → Customize → Connectors → Google Calendar → Connect, and allow access. Then click Try again.")
                    }
                }
                let old = Config.load()
                let oldNames = Set(old?.calendars.map(\.id) ?? [])
                let oldRules = (try? String(contentsOf: Paths.rules, encoding: .utf8)) ?? ""
                list.sort { ($0.primary ? 0 : 1, $0.skip ? 1 : 0, $0.name.lowercased()) < ($1.primary ? 0 : 1, $1.skip ? 1 : 0, $1.name.lowercased()) }
                let rows = list.map { c -> Row in
                    var purpose = c.purpose
                    // Keep what you wrote last time when setting up again.
                    if let line = oldRules.split(separator: "\n").first(where: { $0.hasPrefix("| \(c.name) | ") }) {
                        let p = line.dropFirst("| \(c.name) | ".count).dropLast(2)
                        if !p.hasPrefix("Not sure yet") { purpose = String(p) }
                    }
                    let include = old != nil && old?.backend == backend ? oldNames.contains(c.id) : !c.skip
                    return Row(id: c.id, name: c.name, include: include, purpose: c.primary ? "Everything that doesn't fit another calendar" : purpose)
                }
                DispatchQueue.main.async {
                    self.busy = false; self.status = ""
                    self.rows = rows
                    let keep = old?.defaultCalendar
                    self.defaultName = rows.first(where: { $0.name == keep && $0.include })?.name
                        ?? rows.first(where: { $0.name == "Main" })?.name ?? rows.first(where: { $0.include })?.name ?? ""
                    self.step = .choose
                }
            } catch {
                DispatchQueue.main.async {
                    self.problemAction = backend == "apple" ? (AppleCalendar.hasAccess ? "" : "settings") : "connectors"
                    self.fail(error.localizedDescription, retry: self.loadCalendars)
                }
            }
        }
    }

    func fail(_ msg: String, retry: @escaping () -> Void) { busy = false; status = ""; problem = msg; self.retry = retry; step = .problem }

    var included: [Row] { rows.filter(\.include) }

    func save() {
        let chosen = included
        guard !chosen.isEmpty else { return }
        let def = chosen.contains(where: { $0.name == defaultName }) ? defaultName : chosen[0].name
        let first = name.trimmingCharacters(in: .whitespaces).isEmpty ? "me" : name.trimmingCharacters(in: .whitespaces)
        var purposes: [String: String] = [:]
        for r in chosen { purposes[r.name] = r.name == def ? "Everything that doesn't fit another calendar" : r.purpose.trimmingCharacters(in: .whitespaces) }
        let never = rows.filter { !$0.include }.map(\.name)
        let cfg = Config(name: first, timezone: TimeZone.current.identifier, model: "sonnet", claude: claude, backend: backend,
                         defaultCalendar: def, calendars: chosen.map { Cal(name: $0.name, id: $0.id) })
        do {
            try cfg.save()
            try Engine.writeRules(name: first, chosen: chosen.map(\.name), purposes: purposes, defaultName: def, never: never)
        } catch { fail("Couldn't save your settings: \(error.localizedDescription)", retry: { [weak self] in self?.step = .choose }); return }
        phoneText = backend == "google" ? Engine.phoneText(chosen: chosen.map(\.name), purposes: purposes, defaultName: def,
                                                           never: never, timezone: cfg.timezone) : ""
        if !Paths.isTest {
            if openAtLogin { try? SMAppService.mainApp.register() } else { try? SMAppService.mainApp.unregister() }
        }
        Shortcuts.install()
        step = .done
        onFinish?()
    }
}

struct SetupView: View {
    @ObservedObject var m: SetupModel
    var close: () -> Void
    var tryIt: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 40, height: 40)
                Text("Calendar Autopilot").font(.title2.bold())
            }
            Divider()
            content
            Spacer(minLength: 0)
        }
        .padding(22)
        .frame(width: 560, height: 560)
    }

    @ViewBuilder var content: some View {
        switch m.step {
        case .welcome:
            Text("Turn a text, email, or screenshot into a calendar event in two clicks.").font(.headline)
            bullet("Highlight text anywhere, then press **Control + Option + C**.")
            bullet("Or press **Control + Option + S** and drag a box around an event on screen.")
            bullet("A small card fills in the event. Fix anything, click **Add**. Nothing is added until you do.")
            Text("Setup takes about 2 minutes. You need a Claude Pro or Max plan.").foregroundStyle(.secondary)
            footer { button("Get started", primary: true, action: m.start) }
        case .installClaude:
            Text("Install Claude Code").font(.headline)
            Text("Calendar Autopilot uses Claude Code (part of your Claude plan) to read your messages. It's a free download from Anthropic.")
            footer { button("Install Claude Code", primary: true, action: m.installClaude) }
        case .signIn:
            Text("Sign in to Claude").font(.headline)
            Text("Click Sign in. A Terminal window opens and your browser shows the Claude sign-in page. Log in with your Claude account and click Authorize. This window moves on by itself when you're done.")
            footer {
                button("Check again", primary: false) { m.checkSignedIn(auto: false) }
                button("Sign in", primary: true, action: m.signIn)
            }
        case .which:
            Text("Which calendar app do you use?").font(.headline)
            Picker("", selection: $m.backend) {
                Text("Apple Calendar: the Calendar app on your Mac and iPhone (iCloud, or any account added to it)").tag("apple")
                Text("Google Calendar: calendar.google.com, added through Claude").tag("google")
            }
            .pickerStyle(.radioGroup).labelsHidden()
            if m.backend == "apple" {
                Text("Next, your Mac asks to give Calendar Autopilot full access to your Calendar. Click **Allow Full Access**. It only adds events you approve.")
                    .foregroundStyle(.secondary)
            }
            footer { button("Continue", primary: true, action: m.loadCalendars) }
        case .loading:
            EmptyView()
        case .choose:
            chooser
        case .done:
            Text("You're all set!").font(.headline)
            bullet("Highlight text anywhere → **Control + Option + C** (or right-click → Services → Add to Calendar with Claude)")
            bullet("Screenshot an event → **Control + Option + S**, then drag a box")
            bullet("The calendar icon in your menu bar has the same options, plus Add from Clipboard.")
            if !m.phoneText.isEmpty {
                Text("**On your phone too (optional):** paste this into claude.ai → Settings → Your Claude → Instructions. Then share a text or screenshot to the Claude app and type **cal**.")
                    .padding(.top, 4)
                ScrollView { Text(m.phoneText).font(.caption).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                    .frame(height: 90).padding(6).background(Color(nsColor: .textBackgroundColor)).cornerRadius(6)
                button("Copy phone instructions", primary: false) {
                    NSPasteboard.general.clearContents(); NSPasteboard.general.setString(m.phoneText, forType: .string)
                }
            }
            footer {
                button("Done", primary: false, action: close)
                button("Try it with a sample", primary: true, action: tryIt)
            }
        case .problem:
            Text("Something needs fixing").font(.headline)
            Text(m.problem).textSelection(.enabled)
            footer {
                if m.problemAction == "settings" {
                    button("Open Settings", primary: false) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!)
                    }
                } else if m.problemAction == "connectors" {
                    button("Open claude.ai", primary: false) { NSWorkspace.shared.open(URL(string: "https://claude.ai/new#customize/connectors/yours")!) }
                }
                button("Try again", primary: true) { m.retry() }
            }
        }
        if m.busy {
            HStack(spacing: 8) { ProgressView().controlSize(.small); Text(m.status).foregroundStyle(.secondary) }
        }
    }

    var chooser: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Your first name").frame(width: 110, alignment: .leading)
                TextField("First name", text: $m.name).frame(width: 200)
                Text("Claude uses it when it asks you something.").font(.caption).foregroundStyle(.secondary)
            }
            Text("Tick the calendars events can go on, and say in a few words what goes on each. Claude learns when you correct it.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView {
                VStack(spacing: 6) {
                    ForEach($m.rows) { $r in
                        HStack(spacing: 8) {
                            Toggle("", isOn: $r.include).labelsHidden()
                            Text(r.name).lineLimit(1).frame(width: 150, alignment: .leading)
                                .foregroundStyle(r.include ? .primary : .secondary)
                            TextField(r.name == m.defaultName ? "Everything else" : "What goes here (blank = ask me)", text: $r.purpose)
                                .disabled(!r.include || r.name == m.defaultName)
                        }
                    }
                }.padding(.trailing, 6)
            }
            HStack {
                Text("When nothing fits, use")
                Picker("", selection: $m.defaultName) {
                    ForEach(m.included) { Text($0.name).tag($0.name) }
                }.labelsHidden().frame(width: 220)
            }
            Toggle("Open Calendar Autopilot when I log in", isOn: $m.openAtLogin)
            footer { button("Save", primary: true, action: m.save).disabled(m.included.isEmpty) }
        }
    }

    func bullet(_ s: LocalizedStringKey) -> some View {
        HStack(alignment: .top, spacing: 8) { Text("•"); Text(s).fixedSize(horizontal: false, vertical: true) }
    }

    func footer<V: View>(@ViewBuilder _ v: () -> V) -> some View {
        HStack { Spacer(); v() }.padding(.top, 6).disabled(m.busy)
    }

    func button(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Group {
            if primary { Button(title, action: action).keyboardShortcut(.defaultAction) }
            else { Button(title, action: action) }
        }
    }
}

final class SetupWindow {
    static var current: NSWindow?
    static var model: SetupModel?

    static func show() {
        if let w = current { w.makeKeyAndOrderFront(nil); NSApp.activate(ignoringOtherApps: true); return }
        let m = SetupModel()
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 560, height: 560), styleMask: [.titled, .closable],
                         backing: .buffered, defer: false)
        w.title = "Calendar Autopilot Setup"
        w.isReleasedWhenClosed = false
        w.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        w.contentView = NSHostingView(rootView: SetupView(m: m, close: { w.close() }, tryIt: {
            w.close()
            AppDelegate.shared?.openSample()
        }))
        w.center()
        NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: w, queue: .main) { _ in
            current = nil; model = nil
        }
        current = w; model = m
        w.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}
