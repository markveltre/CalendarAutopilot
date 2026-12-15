import AppKit
import ServiceManagement

/// Keyboard shortcuts: Control+Option+C comes from a macOS Service (so it can read the highlighted text in any
/// app without extra permissions); Control+Option+S is a global hotkey owned by the app.
enum Shortcuts {
    static let serviceTitle = "Add to Calendar with Claude"
    static let serviceMessage = "addToCalendar"

    static func install() {
        guard !Paths.isTest else { return }
        let fm = FileManager.default
        // Older script-based versions of Calendar Autopilot used these Quick Actions; the app replaces them.
        let services = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Services")
        for old in ["Add to Calendar with Claude.workflow", "Screenshot to Calendar.workflow"] {
            let url = services.appendingPathComponent(old)
            if fm.fileExists(atPath: url.path) { try? fm.trashItem(at: url, resultingItemURL: nil) }
        }
        let bundleID = Bundle.main.bundleIdentifier ?? "com.markveltre.calendarautopilot"
        let entry = "{enabled_context_menu=1;enabled_services_menu=1;key_equivalent=\"^~c\";presentation_modes={ContextMenu=1;ServicesMenu=1;};}"
        Claude.shell("/usr/bin/defaults", ["write", "pbs", "NSServicesStatus", "-dict-add",
                                           "\(bundleID) - \(serviceTitle) - \(serviceMessage)", entry], timeout: 20)
        Claude.shell("/System/Library/CoreServices/pbs", ["-update"], timeout: 30)
        NSUpdateDynamicServices()
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    static weak var shared: AppDelegate?
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private var shotKey: HotKey?
    private var loginItem: NSMenuItem?

    func applicationDidFinishLaunching(_ notification: Notification) {
        AppDelegate.shared = self
        Paths.ensure()
        Paths.cleanInbox()
        NSApp.mainMenu = editMenu()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: "calendar.badge.plus", accessibilityDescription: "Calendar Autopilot")
            button.image?.isTemplate = true
        }
        statusItem.menu = buildMenu()

        NSApp.servicesProvider = self
        NSUpdateDynamicServices()
        // Control+Option+S
        shotKey = HotKey(keyCode: 1 /* kVK_ANSI_S */, modifiers: 0x1000 | 0x0800 /* control | option */, id: 1) { [weak self] in
            self?.screenshot()
        }

        let args = CommandLine.arguments
        // Test mode only: add a throwaway event through the real code path, then remove it, then quit.
        if Paths.isTest, let i = args.firstIndex(of: "--selftest"), i + 1 < args.count, let cfg = Config.load() {
            let cal = args[i + 1]
            DispatchQueue.global().async {
                let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
                let day = f.string(from: Date().addingTimeInterval(86400))
                do {
                    let r = try Engine.create(["title": "Calendar Autopilot self-test", "date": day, "start": "03:00", "end": "03:15",
                                               "calendar": cal, "allDay": false], cfg: cfg)
                    let id = r["id"] as? String ?? ""
                    CardWindow.debug("selftest create ok id=\(id)")
                    try Engine.delete(calendar: cal, id: id, cfg: cfg)
                    CardWindow.debug("selftest delete ok")
                } catch { CardWindow.debug("selftest error: \(error.localizedDescription)") }
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        if Paths.isTest, args.contains("--share-test") {
            do { CardWindow.debug("share dmg: \(try ShareApp.makeDiskImage(name: ShareApp.appName).path)") }
            catch { CardWindow.debug("share error: \(error.localizedDescription)") }
            if args.contains("--share-picker") { shareApp() } else { NSApp.terminate(nil) }
            return
        }
        let existingUser = Config.load() != nil || TutorialGate.hadPreferencesAtLaunch
        var otherWindowShowing = true
        if let i = args.firstIndex(of: "--card"), i + 1 < args.count {
            CardWindow.show(item: URL(fileURLWithPath: args[i + 1]))
        } else if !Paths.isTest, !args.contains("--setup"),
                  // Shows once, on first launch, before setup. Anyone already set up (or with saved
                  // settings) from before the tutorial existed never gets it forced on them.
                  TutorialGate.showAtLaunch(isExistingUser: existingUser) {
            showTutorial()
        } else if args.contains("--setup") || Config.load() == nil {
            SetupWindow.show()
        } else {
            otherWindowShowing = false
        }
        // Every launch: records this version; after an update shows what changed (WhatsNew.swift).
        if !Paths.isTest { WhatsNew.launch(isExistingUser: existingUser, canShow: !otherWindowShowing) }
        // Public builds update themselves quietly, while no card or window is open (AutoUpdate.swift).
        if !Paths.isTest { AutoUpdate.shared.start() }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

    /// Opening the app again (double-click in Applications) shows setup if it isn't done, else the menu tips.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if Config.load() == nil { SetupWindow.show() } else if !flag { howTo() }
        return false
    }

    // MARK: - Menu

    @MainActor private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        func item(_ title: String, _ action: Selector, _ key: String = "", _ mods: NSEvent.ModifierFlags = []) -> NSMenuItem {
            let i = NSMenuItem(title: title, action: action, keyEquivalent: key)
            i.keyEquivalentModifierMask = mods
            i.target = self
            menu.addItem(i)
            return i
        }
        let header = NSMenuItem(title: "Highlight text, then press ⌃⌥C", action: nil, keyEquivalent: "")
        header.isEnabled = false
        menu.addItem(header)
        _ = item("Add from Screenshot", #selector(screenshot), "s", [.control, .option])
        _ = item("Add from Clipboard", #selector(fromClipboard))
        menu.addItem(.separator())
        _ = item("Set Up Calendars…", #selector(setup))
        _ = item("Edit Calendar Rules…", #selector(editRules))
        loginItem = item("Open at Login", #selector(toggleLogin))
        menu.addItem(AutoUpdate.shared.menuItem)
        _ = item("Show Tutorial…", #selector(openTutorial))
        menu.addItem(WhatsNew.menuItem())
        _ = item("How to Use", #selector(howTo))
        _ = item(ShareApp.menuTitle, #selector(shareApp))
        menu.addItem(.separator())
        _ = item("Quit Calendar Autopilot", #selector(quit), "q", [.command])
        menu.delegate = self
        return menu
    }

    private func editMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem(); main.addItem(appItem)
        let appMenu = NSMenu(); appItem.submenu = appMenu
        appMenu.addItem(withTitle: "Quit Calendar Autopilot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        let editItem = NSMenuItem(); main.addItem(editItem)
        let edit = NSMenu(title: "Edit"); editItem.submenu = edit
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let winItem = NSMenuItem(); main.addItem(winItem)
        let win = NSMenu(title: "Window"); winItem.submenu = win
        win.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        return main
    }

    // MARK: - Capturing

    /// Saves what you captured and opens a card for it.
    func open(text: String) {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return }
        guard Config.load() != nil else { SetupWindow.show(); return }
        let url = Paths.newItem(ext: "txt")
        do { try String(t.prefix(20000)).write(to: url, atomically: true, encoding: .utf8) } catch { return }
        CardWindow.show(item: url)
    }

    func openSample() {
        open(text: "Hey! Want to grab coffee tomorrow at 10am at the Starbucks on Main St?")
    }

    @objc func screenshot() {
        guard Config.load() != nil else { SetupWindow.show(); return }
        // Without Screen Recording permission, screencapture lets you drag a box but saves nothing.
        guard CGPreflightScreenCaptureAccess() else { askForScreenRecording(); return }
        let url = Paths.newItem(ext: "png")
        DispatchQueue.global(qos: .userInitiated).async {
            let (status, _, _) = Claude.shell("/usr/sbin/screencapture", ["-i", url.path], timeout: 600)
            let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
            DispatchQueue.main.async {
                if size > 0 { CardWindow.show(item: url) }
                else if status == 0 { self.askForScreenRecording() }   // Esc exits 1; 0 with no file = blocked
            }
        }
    }

    private func askForScreenRecording() {
        CGRequestScreenCaptureAccess()   // puts Calendar Autopilot in the Screen Recording list
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Calendar Autopilot needs Screen Recording"
        a.informativeText = "To read screenshots, turn on Calendar Autopilot in System Settings > Privacy & Security > Screen & System Audio Recording. Then quit Calendar Autopilot from its menu bar icon and open it again."
        a.addButton(withTitle: "Open Settings")
        a.addButton(withTitle: "Not Now")
        if a.runModal() == .alertFirstButtonReturn,
           let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(u)
        }
    }

    @objc func fromClipboard() {
        let pb = NSPasteboard.general
        if let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            open(text: s); return
        }
        if let img = NSImage(pasteboard: pb), let tiff = img.tiffRepresentation,
           let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) {
            guard Config.load() != nil else { SetupWindow.show(); return }
            let url = Paths.newItem(ext: "png")
            if (try? png.write(to: url)) != nil { CardWindow.show(item: url) }
            return
        }
        alert("Nothing to add", "Copy some text or an image first, then choose Add from Clipboard.")
    }

    /// macOS Service: "Add to Calendar with Claude" (right-click menu, and Control+Option+C).
    @objc func addToCalendar(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        if let s = pboard.string(forType: .string) { open(text: s) }
    }

    // MARK: - Other menu items

    @objc func setup() { SetupWindow.show() }

    @objc func editRules() {
        let textEdit = URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([Paths.rules], withApplicationAt: textEdit, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc func toggleLogin() {
        let s = SMAppService.mainApp
        if s.status == .enabled { try? s.unregister() } else { try? s.register() }
    }

    @MainActor @objc func openTutorial() { showTutorial() }

    /// The paged tour (TutorialPages.swift). Before setup is done, setup opens when it closes.
    @MainActor private func showTutorial() {
        let needsSetup = Config.load() == nil
        TutorialWindow.show(CalendarTutorial.make(beforeSetup: needsSetup), onClose: {
            if Config.load() == nil { SetupWindow.show() }
        })
    }

    @objc func howTo() {
        alert("How to use Calendar Autopilot", """
        • Highlight text anywhere (Messages, Mail, a web page), then press Control + Option + C. Or right-click it → Services → Add to Calendar with Claude.
        • Press Control + Option + S and drag a box around an event on your screen.
        • Or copy something and choose Add from Clipboard in the menu bar.

        A small card fills in the event. Yellow fields are guesses. Fix anything, then click Add. Nothing goes on your calendar until you do, and there's an Undo.

        To change which calendars it uses, choose Set Up Calendars… in the menu bar.
        """)
    }

    /// Sends a fresh copy of this app (as a .dmg) through AirDrop, Messages, Mail, …
    @MainActor @objc func shareApp() { ShareApp.shared.share(from: statusItem.button) }

    @objc func quit() { NSApp.terminate(nil) }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

extension AppDelegate: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
