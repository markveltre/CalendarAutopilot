import AppKit
import SwiftUI

/// A first-run tutorial: several pages, each with a picture, a short title and one or two
/// sentences, plus Continue/Back, page dots and Skip. Apple-style welcome tour.
///
/// To use it in an app:
/// 1. Copy this file into the app's Sources and write the app's pages
///    (`TutorialPages.swift`: a `@MainActor` function returning a `Tutorial`).
/// 2. First line of main.swift: `TutorialGate.noteLaunch()` (before anything writes preferences).
/// 3. At launch: `if TutorialGate.showAtLaunch(isExistingUser: …) { TutorialWindow.show(tour) }`.
///    Pass true for anyone who set the app up before the tour existed, so they never get it
///    forced on them. Also counts anyone whose preferences existed before this launch.
/// 4. A menu item "Show Tutorial…" that calls `TutorialWindow.show(tour)`.
///
/// Keyboard: Return or → continues, ← goes back, Esc skips. VoiceOver reads each page's
/// picture label, title and text, and the dots say "Page 2 of 6" (adjustable with VO-↑/↓).
/// Reduce Motion swaps the slide for a cross-fade.
/// `TutorialRenderer.render` draws every page offscreen to PNGs (no window opens).
///
/// Canonical copy: ~/Projects/_shared/Tutorial.swift. Copy it into each app rather than editing it there.
/// Compiles in Swift 5 and strict Swift 6 packages, macOS 13 and later.

/// One page of the tour.
struct TutorialPage {
    /// SF Symbol for the default picture (a tile on a soft gradient).
    var symbol: String
    /// Two colours for the tile and the background wash.
    var colors: [Color]
    var title: String
    /// One or two sentences.
    var body: String
    /// What VoiceOver says for the picture.
    var pictureLabel: String
    /// Optional custom picture drawn in place of the tile.
    var picture: (@MainActor () -> AnyView)? = nil
    /// Optional button under the text, such as "Open Accessibility Settings".
    var action: TutorialAction? = nil
}

struct TutorialAction {
    var title: String
    var run: @MainActor () -> Void
}

struct Tutorial {
    var appName: String
    var pages: [TutorialPage]
    /// The last page's button.
    var finishTitle = "Get Started"
}

// MARK: - When to show it

/// Shows the tour once, on first launch only.
enum TutorialGate {
    static let seenKey = "tutorialSeen"

    /// Whether this app's preferences already held anything when it launched, taken by `noteLaunch()`.
    /// Written once, at the top of main.swift, before any other code runs.
    nonisolated(unsafe) static var hadPreferencesAtLaunch = false

    /// Call first thing in main.swift, before anything writes to the app's preferences.
    static func noteLaunch(bundleID: String? = Bundle.main.bundleIdentifier, defaults: UserDefaults = .standard) {
        hadPreferencesAtLaunch = hadPreferences(bundleID: bundleID, defaults: defaults)
    }

    static func hadPreferences(bundleID: String?, defaults: UserDefaults) -> Bool {
        guard let bundleID else { return false }
        return !(defaults.persistentDomain(forName: bundleID) ?? [:]).isEmpty
    }

    /// True only for someone who has never seen the tour and is new to the app. Someone who
    /// already used the app is marked as having seen it, so it is never forced on them later.
    static func showAtLaunch(isExistingUser: Bool, defaults: UserDefaults = .standard) -> Bool {
        if defaults.bool(forKey: seenKey) { return false }
        if isExistingUser {
            defaults.set(true, forKey: seenKey)
            return false
        }
        return true
    }

    static func markSeen(_ defaults: UserDefaults = .standard) {
        defaults.set(true, forKey: seenKey)
    }
}

// MARK: - Window

@MainActor
final class TutorialWindow: NSObject, NSWindowDelegate {
    static let size = CGSize(width: 620, height: 560)
    private static var current: TutorialWindow?

    private let window: NSWindow
    private var onClose: (() -> Void)?

    /// Opens the tour (or brings an open one forward). `onClose` runs once when it closes,
    /// whether the person finished, skipped or closed the window.
    static func show(_ tour: Tutorial, onClose: (() -> Void)? = nil) {
        if let open = current {
            NSApp.activate(ignoringOtherApps: true)
            open.window.makeKeyAndOrderFront(nil)
            return
        }
        let controller = TutorialWindow(tour, onClose: onClose)
        current = controller
        NSApp.activate(ignoringOtherApps: true)
        controller.window.center()
        controller.window.makeKeyAndOrderFront(nil)
    }

    private init(_ tour: Tutorial, onClose: (() -> Void)?) {
        window = NSWindow(contentRect: NSRect(origin: .zero, size: Self.size),
                          styleMask: [.titled, .closable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        self.onClose = onClose
        super.init()
        window.title = "Welcome to \(tour.appName)"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: TutorialView(tour: tour) { [weak self] in
            self?.window.close()
        })
    }

    func windowWillClose(_ notification: Notification) {
        TutorialGate.markSeen()
        let done = onClose
        onClose = nil
        Self.current = nil
        // After the window has gone, so a setup window that follows comes up in front.
        DispatchQueue.main.async { done?() }
    }
}

// MARK: - The pages

struct TutorialView: View {
    let tour: Tutorial
    let close: () -> Void
    @State private var index: Int
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var scheme
    @AccessibilityFocusState private var titleFocused: Bool
    /// False for offscreen renders: ImageRenderer draws nothing for a view with accessibility focus.
    private let live: Bool

    init(tour: Tutorial, startAt: Int = 0, live: Bool = true, close: @escaping () -> Void) {
        self.tour = tour
        self.close = close
        self.live = live
        _index = State(initialValue: min(max(startAt, 0), max(tour.pages.count - 1, 0)))
    }

    private var page: TutorialPage { tour.pages[index] }
    private var isLast: Bool { index == tour.pages.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                content
                    .id(index)
                    .transition(transition)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .clipped()
            footer
        }
        .frame(width: TutorialWindow.size.width, height: TutorialWindow.size.height)
        .background(TutorialPalette.background(scheme))
        .background(shortcuts)
    }

    private var content: some View {
        VStack(spacing: 0) {
            ZStack {
                LinearGradient(colors: page.colors.map { $0.opacity(scheme == .dark ? 0.28 : 0.16) },
                               startPoint: .topLeading, endPoint: .bottomTrailing)
                if let picture = page.picture {
                    picture()
                } else {
                    TutorialTile(symbol: page.symbol, colors: page.colors)
                }
            }
            .frame(height: 290)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(page.pictureLabel)
            .accessibilityAddTraits(.isImage)

            VStack(spacing: 10) {
                Text(page.title)
                    .font(.system(size: 26, weight: .bold))
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                    .modifier(TitleFocus(live: live, focused: $titleFocused))
                Text(page.body)
                    .font(.system(size: 15))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
                if let action = page.action {
                    Button(action.title) { action.run() }
                        .buttonStyle(TutorialButtonStyle(kind: .link))
                        .padding(.top, 4)
                }
            }
            .padding(.horizontal, 56)
            .padding(.top, 26)
        }
    }

    private var footer: some View {
        ZStack {
            TutorialDots(count: tour.pages.count, index: index) { go(to: $0) }
            HStack(spacing: 10) {
                if !isLast {
                    Button("Skip") { close() }
                        .buttonStyle(TutorialButtonStyle(kind: .plain))
                        .accessibilityHint("Closes the tutorial. You can open it again from the menu bar.")
                }
                Spacer()
                if index > 0 {
                    Button("Back") { go(to: index - 1) }
                        .buttonStyle(TutorialButtonStyle(kind: .secondary))
                }
                Button(isLast ? tour.finishTitle : "Continue") { next() }
                    .buttonStyle(TutorialButtonStyle(kind: .prominent))
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(.horizontal, 24)
        .padding(.bottom, 22)
        .padding(.top, 8)
    }

    /// Arrow keys and Esc, on buttons nobody sees or hears.
    private var shortcuts: some View {
        ZStack {
            Button("") { next() }.keyboardShortcut(.rightArrow, modifiers: [])
            Button("") { if index > 0 { go(to: index - 1) } }.keyboardShortcut(.leftArrow, modifiers: [])
            Button("") { close() }.keyboardShortcut(.cancelAction)
        }
        .opacity(0)
        .accessibilityHidden(true)
    }

    private var transition: AnyTransition {
        if reduceMotion { return .opacity }
        return .asymmetric(insertion: .move(edge: forward ? .trailing : .leading).combined(with: .opacity),
                           removal: .move(edge: forward ? .leading : .trailing).combined(with: .opacity))
    }

    private func next() {
        if isLast { close() } else { go(to: index + 1) }
    }

    private func go(to target: Int) {
        guard tour.pages.indices.contains(target), target != index else { return }
        forward = target > index
        withAnimation(reduceMotion ? .easeInOut(duration: 0.2) : .spring(response: 0.42, dampingFraction: 0.9)) {
            index = target
        }
        // VoiceOver starts the new page at its title.
        DispatchQueue.main.async { titleFocused = true }
    }
}

/// Moves VoiceOver to the page title (live window only).
private struct TitleFocus: ViewModifier {
    var live: Bool
    var focused: AccessibilityFocusState<Bool>.Binding

    func body(content: Content) -> some View {
        if live { content.accessibilityFocused(focused) } else { content }
    }
}

/// The default picture: a big rounded tile with the page's symbol.
struct TutorialTile: View {
    var symbol: String
    var colors: [Color]

    var body: some View {
        RoundedRectangle(cornerRadius: 30, style: .continuous)
            .fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            .frame(width: 132, height: 132)
            .overlay(
                Image(systemName: symbol)
                    .font(.system(size: 62, weight: .medium))
                    .foregroundStyle(.white)
            )
            .shadow(color: (colors.last ?? .black).opacity(0.35), radius: 18, y: 8)
    }
}

struct TutorialDots: View {
    var count: Int
    var index: Int
    var select: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                Circle()
                    .fill(i == index ? Color.primary.opacity(0.75) : Color.primary.opacity(0.2))
                    .frame(width: 7, height: 7)
                    .contentShape(Rectangle().inset(by: -4))
                    .onTapGesture { select(i) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Page \(index + 1) of \(count)")
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: select(index + 1)
            case .decrement: select(index - 1)
            @unknown default: break
            }
        }
    }
}

/// Drawn by hand (not AppKit buttons) so the pages also render offscreen.
struct TutorialButtonStyle: ButtonStyle {
    enum Kind { case prominent, secondary, plain, link }
    var kind: Kind

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: kind == .prominent ? .semibold : .regular))
            .foregroundStyle(foreground)
            .padding(.horizontal, kind == .link ? 0 : 18)
            .padding(.vertical, 7)
            .frame(minWidth: kind == .prominent ? 96 : nil)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(fill)
            )
            .contentShape(Rectangle())
            .opacity(configuration.isPressed ? 0.7 : 1)
    }

    private var foreground: Color {
        switch kind {
        case .prominent: .white
        case .secondary: .primary
        case .plain: .secondary
        case .link: .accentColor
        }
    }

    private var fill: Color {
        switch kind {
        case .prominent: .accentColor
        case .secondary: Color.primary.opacity(0.08)
        case .plain, .link: .clear
        }
    }
}

/// Colours that follow the view's colour scheme, so offscreen renders get them right too.
enum TutorialPalette {
    static func background(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.14, green: 0.14, blue: 0.15) : Color(red: 0.985, green: 0.985, blue: 0.99)
    }

    /// For mock-up cards inside the pictures.
    static func card(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.2, green: 0.2, blue: 0.22) : .white
    }
}

/// A key cap, for pictures that show shortcuts.
struct TutorialKey: View {
    var label: String
    var highlighted = false
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(label)
            .font(.system(size: 22, weight: .semibold, design: .rounded))
            .foregroundStyle(highlighted ? Color.white : Color.primary)
            .frame(minWidth: 52, minHeight: 52)
            .padding(.horizontal, label.count > 2 ? 10 : 0)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(highlighted ? Color.accentColor : TutorialPalette.card(scheme))
                    .shadow(color: .black.opacity(0.18), radius: 0, y: 2)
                    .shadow(color: .black.opacity(0.08), radius: 8, y: 4)
            )
    }
}

// MARK: - Offscreen renders

@MainActor
enum TutorialRenderer {
    /// Draws every page to `page-01-light.png`, `page-01-dark.png`, … in `folder`. Opens no window.
    @discardableResult
    static func render(_ tour: Tutorial, to folder: URL, schemes: [ColorScheme] = [.light, .dark]) throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var written: [URL] = []
        for scheme in schemes {
            for i in tour.pages.indices {
                let view = TutorialView(tour: tour, startAt: i, live: false, close: {})
                    .environment(\.colorScheme, scheme)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                guard let image = renderer.cgImage,
                      let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
                else { throw CocoaError(.fileWriteUnknown) }
                let name = String(format: "page-%02d-%@.png", i + 1, scheme == .dark ? "dark" : "light")
                let url = folder.appendingPathComponent(name)
                try png.write(to: url)
                written.append(url)
            }
        }
        return written
    }
}
