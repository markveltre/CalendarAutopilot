import AppKit
import Sparkle

/// Silent auto-updates for Mark's Mac apps (Sparkle 2). Drop this file into an app's Sources.
///
/// What people see: nothing. New versions download in the background and install themselves
/// quietly: the app restarts once the person has been away from the Mac for a minute and the
/// app has no window or menu open (and isn't busy), or else the next time they quit it.
/// After the restart, WhatsNew.swift shows what changed. A menu item "Install Updates
/// Automatically" (on by default) turns the silent install off: Sparkle then asks first, with
/// its usual "A new version is available" window.
///
/// Only public builds made by ~/Projects/_shared/release-app.sh update: they carry
/// `AutoUpdatePublicBuild = YES` plus `SUFeedURL` and `SUPublicEDKey` in Info.plist. Local
/// builds (./build.sh) never check for updates and hide the menu item, so a development copy is
/// never swapped for a downloaded one.
///
/// To use it in an app (the full checklist is in ~/Projects/_shared/README.md):
/// 1. Package.swift: depend on Sparkle and add the `@executable_path/../Frameworks` rpath.
/// 2. build.sh: copy Sparkle.framework into Contents/Frameworks (before signing the app).
/// 3. At launch: `AutoUpdate.shared.start(isBusy: { /* true while the app is in the middle of something */ })`.
/// 4. Menu: `menu.addItem(AutoUpdate.shared.menuItem)` (hidden in local builds).
///
/// Canonical copy: ~/Projects/_shared/AutoUpdate.swift. Copy it into each app rather than editing it there.
/// Compiles in Swift 5 and strict Swift 6 packages, macOS 13 and later.
@MainActor
final class AutoUpdate: NSObject {
    static let shared = AutoUpdate()

    /// Info.plist key the release script sets. Without it the updater never starts.
    nonisolated static let publicBuildKey = "AutoUpdatePublicBuild"
    /// How long the Mac must have had no keyboard or mouse input before a quiet restart.
    static let idleSeconds: TimeInterval = 60

    /// "Install Updates Automatically": on = silent, off = Sparkle asks first. Hidden in local builds.
    let menuItem = NSMenuItem(title: "Install Updates Automatically", action: #selector(toggleSilent), keyEquivalent: "")

    private var controller: SPUStandardUpdaterController?
    private var isBusy: () -> Bool = { false }
    private var installNow: (() -> Void)?
    private var waitTimer: Timer?
    private var openMenus = 0

    /// True in builds made by release-app.sh.
    nonisolated static func isPublicBuild(_ info: [String: Any]? = Bundle.main.infoDictionary) -> Bool {
        guard let info, info[publicBuildKey] as? Bool == true,
              let feed = info["SUFeedURL"] as? String, feed.hasPrefix("https://"),
              let key = info["SUPublicEDKey"] as? String, !key.isEmpty else { return false }
        return true
    }

    var isActive: Bool { controller != nil }

    private override init() {
        super.init()
        menuItem.target = self
        menuItem.isHidden = true
    }

    /// Call once at launch. `isBusy` is asked before a quiet restart: return true while the app
    /// is in the middle of something (a request running, a sequence being typed).
    func start(isBusy: (() -> Bool)? = nil) {
        if let isBusy { self.isBusy = isBusy }
        guard controller == nil, AutoUpdate.isPublicBuild() else { return }
        let c = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
        controller = c
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(menuOpened), name: NSMenu.didBeginTrackingNotification, object: nil)
        center.addObserver(self, selector: #selector(menuClosed), name: NSMenu.didEndTrackingNotification, object: nil)
        do {
            try c.updater.start()
        } catch {
            controller = nil
            NSLog("AutoUpdate: updater did not start: \(error.localizedDescription)")
            return
        }
        c.updater.automaticallyChecksForUpdates = true
        menuItem.isHidden = false
        menuItem.state = c.updater.automaticallyDownloadsUpdates ? .on : .off
    }

    /// Whether downloaded updates install by themselves (Sparkle remembers this setting).
    var installsSilently: Bool {
        get { controller?.updater.automaticallyDownloadsUpdates ?? false }
        set {
            controller?.updater.automaticallyDownloadsUpdates = newValue
            menuItem.state = newValue ? .on : .off
            if !newValue { stopWaiting() }
        }
    }

    @objc private func toggleSilent() { installsSilently.toggle() }

    @objc private func menuOpened() { openMenus += 1 }
    @objc private func menuClosed() { openMenus = max(0, openMenus - 1) }

    // MARK: Quiet restart

    fileprivate func updateReady(_ install: @escaping () -> Void) {
        installNow = install
        waitTimer?.invalidate()
        let timer = Timer(timeInterval: 15, repeats: true) { _ in
            MainActor.assumeIsolated { AutoUpdate.shared.installIfQuiet() }
        }
        RunLoop.main.add(timer, forMode: .common)
        waitTimer = timer
    }

    private func stopWaiting() {
        waitTimer?.invalidate()
        waitTimer = nil
        installNow = nil
    }

    private func installIfQuiet() {
        guard let install = installNow, installsSilently, isQuiet else { return }
        stopWaiting()
        install()   // Sparkle installs and relaunches; WhatsNew shows on the next launch.
    }

    /// No input for `idleSeconds`, no menu open, no window of ours on screen, and not busy.
    var isQuiet: Bool {
        AutoUpdate.secondsSinceInput() >= AutoUpdate.idleSeconds && openMenus == 0 && !hasOpenWindow && !isBusy()
    }

    private var hasOpenWindow: Bool {
        NSApp.windows.contains { w in
            w.isVisible && w.level.rawValue < NSWindow.Level.statusBar.rawValue
                && !String(describing: type(of: w)).contains("StatusBar")
        }
    }

    nonisolated static func secondsSinceInput() -> TimeInterval {
        // ~0 = any input event (kCGAnyInputEventType).
        guard let any = CGEventType(rawValue: ~0) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: any)
    }
}

extension AutoUpdate: SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                 immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        // Silent mode: we choose the moment (idle, nothing open). Sparkle also installs on quit.
        guard installsSilently else { return false }
        updateReady(immediateInstallHandler)
        return true
    }

    // Never ask "Check for updates automatically?": the public build is made to update.
    func updaterShouldPromptForPermissionToCheck(forUpdates updater: SPUUpdater) -> Bool { false }
}

extension AutoUpdate: @preconcurrency SPUStandardUserDriverDelegate {
    // Menu bar app with no Dock icon: when Sparkle asks (silent install off), its window appears
    // without taking focus from what the person is doing (no NSApp.activate).
    var supportsGentleScheduledUpdateReminders: Bool { true }

    func standardUserDriverShouldHandleShowingScheduledUpdate(_ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool) -> Bool {
        true
    }
}
