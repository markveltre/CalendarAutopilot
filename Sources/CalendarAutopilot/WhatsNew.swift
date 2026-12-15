import AppKit
import SwiftUI

/// "What's New" for Mark's Mac apps: a small Apple-style card on the first launch after an
/// update (app icon, "Updated to 1.1", a few bullets with symbols, "Got it"), plus a
/// "What's New…" menu item that shows it again. A fresh install never gets it.
///
/// The words come from Resources/WhatsNew.json, copied into the app's Resources by build.sh:
///
///     { "1.1": { "title": "A welcome tour and quiet updates",
///                "bullets": [ { "symbol": "sparkles", "text": "A short tour shows how it works." } ] } }
///
/// 3 to 6 plain bullets per version, each with an SF Symbol name. The card shows every version
/// newer than the one the person last saw (newest first, at most 3). release-app.sh refuses to
/// make a release whose version has no entry here.
///
/// To use it in an app:
/// 1. Copy this file into Sources and add Resources/WhatsNew.json; in build.sh:
///    `cp Resources/WhatsNew.json "$APP/Contents/Resources/WhatsNew.json"`.
/// 2. On EVERY launch, after deciding whether the tutorial shows (one unconditional call):
///    `WhatsNew.launch(isExistingUser: TutorialGate.hadPreferencesAtLaunch, canShow: !tutorialShowing)`
///    It always records this version as seen (so a fresh install never gets "Updated to…" on its
///    second launch) and shows the card only after an update and only if `canShow`.
///    `isExistingUser` tells someone updating from a version without this file from a fresh install
///    (true if this launch found saved settings).
/// 3. Menu: `menu.addItem(WhatsNew.menuItem())`. As a safety net, building the menu also records the
///    version (without showing anything) if the app never called `launch` during that launch.
/// `WhatsNewRenderer.render` draws the card offscreen to PNGs (no window opens).
///
/// Canonical copy: ~/Projects/_shared/WhatsNew.swift. Copy it into each app rather than editing it there.
/// Compiles in Swift 5 and strict Swift 6 packages, macOS 13 and later.

// MARK: - Notes

struct WhatsNewEntry: Equatable {
    struct Bullet: Equatable, Decodable {
        var symbol: String
        var text: String
    }
    var version: String
    var title: String
    var bullets: [Bullet]
}

enum WhatsNewNotes {
    private struct Raw: Decodable {
        var title: String
        var bullets: [WhatsNewEntry.Bullet]
    }

    /// All entries, newest version first.
    static func load(_ data: Data) throws -> [WhatsNewEntry] {
        let raw = try JSONDecoder().decode([String: Raw].self, from: data)
        return raw.map { WhatsNewEntry(version: $0.key, title: $0.value.title, bullets: $0.value.bullets) }
            .sorted { compare($0.version, $1.version) == .orderedDescending }
    }

    /// The app's bundled Resources/WhatsNew.json, or none.
    static func bundled(_ bundle: Bundle = .main) -> [WhatsNewEntry] {
        guard let url = bundle.url(forResource: "WhatsNew", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return [] }
        return (try? load(data)) ?? []
    }

    /// Numeric version order: 1.10 > 1.9, 1.1 == 1.1.0.
    static func compare(_ a: String, _ b: String) -> ComparisonResult {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l < r ? .orderedAscending : .orderedDescending }
        }
        return .orderedSame
    }
}

// MARK: - When to show it

enum WhatsNewGate {
    static let lastSeenKey = "whatsNewLastSeenVersion"
    static let maxVersions = 3

    /// The entries to show on this launch, and records `current` as seen.
    /// - Fresh install (nothing saved, not an existing user): nothing.
    /// - Existing user from before What's New existed: the current version's entry.
    /// - Otherwise: every version after the last one seen, up to `current`, newest first (max 3).
    static func entriesToShow(current: String, notes: [WhatsNewEntry], isExistingUser: Bool,
                              defaults: UserDefaults = .standard) -> [WhatsNewEntry] {
        let lastSeen = defaults.string(forKey: lastSeenKey)
        defaults.set(current, forKey: lastSeenKey)
        let upToCurrent = notes.filter { WhatsNewNotes.compare($0.version, current) != .orderedDescending }
        guard let lastSeen else {
            return isExistingUser ? upToCurrent.filter { WhatsNewNotes.compare($0.version, current) == .orderedSame } : []
        }
        return Array(upToCurrent.filter { WhatsNewNotes.compare($0.version, lastSeen) == .orderedDescending }
            .prefix(maxVersions))
    }

    /// One launch: always records `current` as seen; returns what to show (empty unless `canShow`).
    static func atLaunch(current: String, notes: [WhatsNewEntry], isExistingUser: Bool, canShow: Bool,
                         defaults: UserDefaults = .standard) -> [WhatsNewEntry] {
        let entries = entriesToShow(current: current, notes: notes, isExistingUser: isExistingUser, defaults: defaults)
        return canShow ? entries : []
    }

    /// For the menu item: the newest entries up to this version (max 3).
    static func recent(current: String, notes: [WhatsNewEntry]) -> [WhatsNewEntry] {
        Array(notes.filter { WhatsNewNotes.compare($0.version, current) != .orderedDescending }.prefix(maxVersions))
    }
}

// MARK: - Showing it

@MainActor
enum WhatsNew {
    static var appName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? ProcessInfo.processInfo.processName
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    private static var launchHandled = false

    /// Call on every launch (whatever else shows). Records this version as seen and, after an
    /// update, shows the card if `canShow` (pass false while the tutorial or setup is showing).
    /// Returns true if it showed. Only the first call per launch does anything.
    @discardableResult
    static func launch(isExistingUser: Bool, canShow: Bool = true) -> Bool {
        guard !launchHandled else { return false }
        launchHandled = true
        let entries = WhatsNewGate.atLaunch(current: currentVersion, notes: WhatsNewNotes.bundled(),
                                            isExistingUser: isExistingUser, canShow: canShow)
        guard !entries.isEmpty else { return false }
        WhatsNewWindow.show(entries, appName: appName, afterUpdate: true)
        return true
    }

    /// "What's New…" for the app's menu. Hidden if the app has no notes.
    static func menuItem() -> NSMenuItem {
        // Safety net: if this launch never calls `launch`, still record the version (show nothing).
        DispatchQueue.main.async { MainActor.assumeIsolated { _ = WhatsNew.launch(isExistingUser: false, canShow: false) } }
        let item = NSMenuItem(title: "What\u{2019}s New\u{2026}", action: #selector(WhatsNewMenuTarget.show), keyEquivalent: "")
        item.target = WhatsNewMenuTarget.shared
        item.isHidden = WhatsNewGate.recent(current: currentVersion, notes: WhatsNewNotes.bundled()).isEmpty
        return item
    }
}

@MainActor
final class WhatsNewMenuTarget: NSObject {
    static let shared = WhatsNewMenuTarget()
    @objc func show() {
        let entries = WhatsNewGate.recent(current: WhatsNew.currentVersion, notes: WhatsNewNotes.bundled())
        if !entries.isEmpty { WhatsNewWindow.show(entries, appName: WhatsNew.appName, afterUpdate: false) }
    }
}

@MainActor
final class WhatsNewWindow: NSObject, NSWindowDelegate {
    static let width: CGFloat = 440
    private static var current: WhatsNewWindow?
    private let window: NSWindow

    static func show(_ entries: [WhatsNewEntry], appName: String, afterUpdate: Bool) {
        current?.window.close()
        let controller = WhatsNewWindow(entries, appName: appName, afterUpdate: afterUpdate)
        current = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.window.center()
        controller.window.makeKeyAndOrderFront(nil)
    }

    private init(_ entries: [WhatsNewEntry], appName: String, afterUpdate: Bool) {
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Self.width, height: 400),
                          styleMask: [.titled, .closable, .fullSizeContentView], backing: .buffered, defer: false)
        super.init()
        window.title = "What\u{2019}s New in \(appName)"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        let view = WhatsNewView(entries: entries, appName: appName, icon: NSApp.applicationIconImage,
                                afterUpdate: afterUpdate, close: { [weak self] in self?.window.close() })
        let host = NSHostingView(rootView: view)
        window.contentView = host
        window.setContentSize(host.fittingSize)
    }

    func windowWillClose(_ notification: Notification) {
        if WhatsNewWindow.current === self { WhatsNewWindow.current = nil }
    }
}

// MARK: - The card

struct WhatsNewView: View {
    var entries: [WhatsNewEntry]
    var appName: String
    var icon: NSImage?
    /// "Updated to 1.1" after an update; "What's New in <App>" from the menu.
    var afterUpdate: Bool
    var close: () -> Void
    @Environment(\.colorScheme) private var scheme

    private var heading: String {
        afterUpdate ? "Updated to \(entries.first?.version ?? "")" : "What\u{2019}s New in \(appName)"
    }

    var body: some View {
        VStack(spacing: 0) {
            if let icon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 72, height: 72)
                    .accessibilityHidden(true)
                    .padding(.top, 30)
            }
            Text(heading)
                .font(.system(size: 24, weight: .bold))
                .multilineTextAlignment(.center)
                .padding(.top, 12)
                .accessibilityAddTraits(.isHeader)
            Text(afterUpdate ? appName : "Version \(entries.first?.version ?? "")")
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .padding(.top, 2)

            VStack(alignment: .leading, spacing: 20) {
                ForEach(entries, id: \.version) { entry in
                    VStack(alignment: .leading, spacing: 14) {
                        if entries.count > 1 || !entry.title.isEmpty {
                            Text(entries.count > 1 ? "\(entry.version) \u{2014} \(entry.title)" : entry.title)
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(Array(entry.bullets.enumerated()), id: \.offset) { _, bullet in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: bullet.symbol)
                                    .font(.system(size: 19, weight: .medium))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 28)
                                    .accessibilityHidden(true)
                                Text(bullet.text)
                                    .font(.system(size: 13))
                                    .fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 36)
            .padding(.top, 24)

            Button("Got it", action: close)
                .buttonStyle(WhatsNewButtonStyle())
                .keyboardShortcut(.defaultAction)
                .padding(.horizontal, 36)
                .padding(.top, 28)
                .padding(.bottom, 26)
        }
        .frame(width: WhatsNewWindow.width)
        .background(scheme == .dark ? Color(red: 0.14, green: 0.14, blue: 0.15) : Color(red: 0.985, green: 0.985, blue: 0.99))
    }
}

/// Drawn by SwiftUI (not an AppKit button), so offscreen renders show it.
struct WhatsNewButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 34)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.accentColor))
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.75 : 1)
    }
}

// MARK: - Offscreen renders

@MainActor
enum WhatsNewRenderer {
    /// Draws the card to `whats-new-light.png` / `whats-new-dark.png` in `folder`. Opens no window.
    @discardableResult
    static func render(_ entries: [WhatsNewEntry], appName: String, icon: NSImage?, afterUpdate: Bool = true,
                       to folder: URL, prefix: String = "whats-new",
                       schemes: [ColorScheme] = [.light, .dark]) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var written: [URL] = []
        for scheme in schemes {
            let view = WhatsNewView(entries: entries, appName: appName, icon: icon, afterUpdate: afterUpdate, close: {})
                .environment(\.colorScheme, scheme)
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage,
                  let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            let url = folder.appendingPathComponent("\(prefix)-\(scheme == .dark ? "dark" : "light").png")
            try png.write(to: url)
            written.append(url)
        }
        return written
    }
}
