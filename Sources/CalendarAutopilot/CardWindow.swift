import AppKit
import WebKit

/// The small "Add to Calendar" card: a window showing card.html, which talks to the app through `ca`.
final class CardWindow: NSObject, WKScriptMessageHandlerWithReply, NSWindowDelegate {
    static var open: [CardWindow] = []

    let item: URL
    let window: NSWindow
    let web: WKWebView
    private var closed = false

    static func show(item: URL) {
        let c = CardWindow(item: item)
        open.append(c)
        c.window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(item: URL) {
        self.item = item
        let conf = WKWebViewConfiguration()
        web = WKWebView(frame: NSRect(x: 0, y: 0, width: 380, height: 600), configuration: conf)
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 380, height: 600),
                          styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        super.init()
        conf.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "ca")
        window.title = "Add to Calendar"
        window.contentView = web
        window.level = .floating
        // Show up on whatever Space you're on, even over a full-screen app.
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.minSize = NSSize(width: 340, height: 360)
        // Stagger cards so several don't sit exactly on top of each other.
        if let screen = NSScreen.main?.visibleFrame {
            let n = CGFloat(CardWindow.open.count % 5) * 24
            window.setFrameTopLeftPoint(NSPoint(x: screen.minX + 260 + n, y: screen.maxY - 60 - n))
        }
        if let html = Bundle.main.url(forResource: "card", withExtension: "html") {
            web.loadFileURL(html, allowingReadAccessTo: html.deletingLastPathComponent())
        }
    }

    func windowWillClose(_ notification: Notification) {
        guard !closed else { return }
        closed = true
        CardWindow.debug("windowWillClose\n" + Thread.callStackSymbols.prefix(14).joined(separator: "\n"))
        web.configuration.userContentController.removeScriptMessageHandler(forName: "ca", contentWorld: .page)
        CardWindow.open.removeAll { $0 === self }
    }

    /// Test mode only: a trace in $CA_HOME/debug.log.
    static func debug(_ s: String) {
        guard Paths.isTest else { return }
        let url = Paths.home.appendingPathComponent("debug.log")
        let line = "\(Date()) \(s)\n"
        if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(line.data(using: .utf8)!); try? h.close() }
        else { try? line.write(to: url, atomically: true, encoding: .utf8) }
    }

    private func meta(_ cfg: Config) -> [String: Any] {
        var m: [String: Any] = ["calendars": cfg.names, "default": cfg.defaultCalendar,
                                "kind": item.pathExtension == "png" ? "png" : "txt"]
        if item.pathExtension == "png" {
            let data = (try? Data(contentsOf: item)) ?? Data()
            m["image"] = "data:image/png;base64," + data.base64EncodedString()
        } else {
            m["text"] = (try? String(contentsOf: item, encoding: .utf8)) ?? ""
        }
        return m
    }

    func userContentController(_ ucc: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard let msg = message.body as? [String: Any], let path = msg["path"] as? String else {
            replyHandler(nil, "Something went wrong"); return
        }
        let body = msg["body"] as? [String: Any] ?? [:]
        CardWindow.debug("message: \(path)")
        guard let cfg = Config.load() else {
            replyHandler(nil, "Calendar Autopilot isn't set up yet. Open Set Up Calendars… from the menu bar icon."); return
        }
        if path == "meta" { replyHandler(meta(cfg), nil); return }
        if path == "close" { replyHandler(true, nil); window.close(); return }

        let item = self.item
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result: Any
                switch path {
                case "extract":
                    result = try Engine.extract(item: item, cfg: cfg)
                case "create":
                    let ev = body["event"] as? [String: Any] ?? [:]
                    let r = try Engine.create(ev, cfg: cfg)
                    Engine.learn(title: ev["title"] as? String ?? "", suggested: body["suggested"] as? String ?? "",
                                 chosen: ev["calendar"] as? String ?? "", cfg: cfg)
                    result = r
                case "delete":
                    try Engine.delete(calendar: body["calendar"] as? String ?? "", id: body["id"] as? String ?? "", cfg: cfg)
                    result = ["deleted": true]
                default:
                    throw CAError("Something went wrong")
                }
                CardWindow.debug("reply \(path): ok")
                DispatchQueue.main.async { replyHandler(result, nil) }
            } catch {
                CardWindow.debug("reply \(path): \(error.localizedDescription)")
                DispatchQueue.main.async { replyHandler(nil, error.localizedDescription) }
            }
        }
    }
}
