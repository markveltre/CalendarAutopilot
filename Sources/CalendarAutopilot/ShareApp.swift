import AppKit

/// "Share <App>…" for Mark's Mac apps. Drop this file into any app's Sources and add a menu item
/// that calls `ShareApp.shared.share(from: statusItem.button)`.
///
/// It packs the copy of the app that is running right now (so always the version you have) into
/// "<App>.dmg" — the app, a shortcut to Applications to drag it onto, and the install notes if the
/// app carries them (How-to-Install.txt / Setup Guide.pdf in its Resources) — then opens the Mac's
/// share menu: AirDrop, Messages, Mail, and "Show in Finder" to send it any other way.
/// Builds in both Swift 5 and strict Swift 6 projects.
/// Nothing personal goes in: only the app bundle itself, never its settings.
/// Canonical copy: ~/Projects/_shared/ShareApp.swift. Copy it into each app rather than editing it there.
@MainActor
final class ShareApp: NSObject, @preconcurrency NSSharingServicePickerDelegate {
    static let shared = ShareApp()
    private var busy = false
    private var lastImage: URL?
    private var anchor: NSPanel?

    nonisolated static var appName: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String)
            ?? Bundle.main.bundleURL.deletingPathExtension().lastPathComponent
    }

    /// The menu item title, e.g. "Share Calendar Autopilot…".
    nonisolated static var menuTitle: String { "Share \(appName)…" }

    /// Builds the disk image in the background (a few seconds), then shows the share menu under `view`
    /// (the menu bar icon), or in Finder if there's no view to anchor to.
    func share(from view: NSView?) {
        guard !busy else { return }
        busy = true
        let name = ShareApp.appName
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { try ShareApp.makeDiskImage(name: name) }
            DispatchQueue.main.async {
                self.busy = false
                switch result {
                case .success(let url): self.present(url, from: view)
                case .failure(let error): self.alert("Couldn't make a copy to share", error.localizedDescription)
                }
            }
        }
    }

    /// Makes "<name>.dmg" in a temporary folder and returns it.
    nonisolated static func makeDiskImage(name: String) throws -> URL {
        let fm = FileManager.default
        let base = fm.temporaryDirectory.appendingPathComponent("Share \(name)", isDirectory: true)
        try? fm.removeItem(at: base)
        let stage = base.appendingPathComponent("stage", isDirectory: true)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)

        let app = Bundle.main.bundleURL
        // ditto keeps the code signature and icon intact.
        guard run("/usr/bin/ditto", [app.path, stage.appendingPathComponent(app.lastPathComponent).path]) == 0 else {
            throw ShareError("Couldn't copy the app.")
        }
        try fm.createSymbolicLink(at: stage.appendingPathComponent("Applications"),
                                  withDestinationURL: URL(fileURLWithPath: "/Applications"))
        for (resource, ext, shownAs) in [("How-to-Install", "txt", "How to Install.txt"),
                                         ("Setup Guide", "pdf", "Setup Guide.pdf")] {
            if let u = Bundle.main.url(forResource: resource, withExtension: ext) {
                try? fm.copyItem(at: u, to: stage.appendingPathComponent(shownAs))
            }
        }

        let dmg = base.appendingPathComponent("\(name).dmg")
        let status = run("/usr/bin/hdiutil", ["create", "-quiet", "-volname", name, "-srcfolder", stage.path,
                                              "-fs", "HFS+", "-format", "UDZO", "-ov", dmg.path])
        try? fm.removeItem(at: stage)
        guard status == 0, fm.fileExists(atPath: dmg.path) else { throw ShareError("Couldn't make the disk image.") }
        return dmg
    }

    private func present(_ url: URL, from view: NSView?) {
        lastImage = url
        NSApp.activate(ignoringOtherApps: true)
        let picker = NSSharingServicePicker(items: [url])
        picker.delegate = self
        // Anchor under the menu bar icon when it's on screen; otherwise (a full-screen app hides the
        // menu bar) under the mouse, on whatever Space you're on.
        if let view, let w = view.window, w.occlusionState.contains(.visible) {
            picker.show(relativeTo: view.bounds, of: view, preferredEdge: .minY)
            return
        }
        let p = NSEvent.mouseLocation
        let panel = NSPanel(contentRect: NSRect(x: p.x - 1, y: p.y - 1, width: 2, height: 2),
                            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.orderFrontRegardless()
        anchor = panel
        picker.show(relativeTo: panel.contentView!.bounds, of: panel.contentView!, preferredEdge: .minY)
    }

    func sharingServicePicker(_ picker: NSSharingServicePicker, didChoose service: NSSharingService?) {
        anchor?.orderOut(nil)
        anchor = nil
    }

    // Adds "Show in Finder" so the file can go out any other way (Google Drive, WhatsApp, a USB stick).
    func sharingServicePicker(_ picker: NSSharingServicePicker, sharingServicesForItems items: [Any],
                              proposedSharingServices proposed: [NSSharingService]) -> [NSSharingService] {
        let image = NSImage(systemSymbolName: "folder", accessibilityDescription: nil) ?? NSImage()
        let finder = NSSharingService(title: "Show in Finder", image: image, alternateImage: nil) { [weak self] in
            if let url = self?.lastImage { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        return proposed + [finder]
    }

    @discardableResult
    private nonisolated static func run(_ exe: String, _ args: [String]) -> Int32 {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: exe)
        p.arguments = args
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return -1 }
        p.waitUntilExit()
        return p.terminationStatus
    }

    private func alert(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}

struct ShareError: LocalizedError {
    let message: String
    init(_ m: String) { message = m }
    var errorDescription: String? { message }
}
