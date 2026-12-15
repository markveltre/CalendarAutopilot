import XCTest
@testable import CalendarAutopilot

/// What's New (WhatsNew.swift): when it shows, that Resources/WhatsNew.json is valid and covers
/// this version, and offscreen renders. Set WHATSNEW_RENDER_DIR to keep the PNGs for review.
@MainActor
final class WhatsNewTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "WhatsNewTests-\(UUID().uuidString)"
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    override func setUp() async throws { defaults = UserDefaults(suiteName: suite) }
    override func tearDown() async throws { defaults.removePersistentDomain(forName: suite) }

    private func entry(_ v: String) -> WhatsNewEntry {
        WhatsNewEntry(version: v, title: "t\(v)", bullets: [.init(symbol: "star", text: "x")])
    }

    func testFreshInstallSeesNothingThenUpdatesShowOnce() {
        let notes = ["1.3", "1.2", "1.1"].map(entry)
        XCTAssertEqual(WhatsNewGate.entriesToShow(current: "1.1", notes: notes, isExistingUser: false, defaults: defaults), [])
        XCTAssertEqual(WhatsNewGate.entriesToShow(current: "1.3", notes: notes, isExistingUser: true, defaults: defaults).map(\.version), ["1.3", "1.2"])
        XCTAssertEqual(WhatsNewGate.entriesToShow(current: "1.3", notes: notes, isExistingUser: true, defaults: defaults), [])
    }

    /// Fresh install: launch 1 shows the tutorial (no card), launch 2 finds saved settings but must
    /// still not say "Updated to…". The next real update does show.
    func testFreshInstallSecondLaunchShowsNoCard() {
        let notes = ["1.2", "1.1"].map(entry)
        XCTAssertEqual(WhatsNewGate.atLaunch(current: "1.1", notes: notes, isExistingUser: false, canShow: false, defaults: defaults), [])
        XCTAssertEqual(WhatsNewGate.atLaunch(current: "1.1", notes: notes, isExistingUser: true, canShow: true, defaults: defaults), [])
        XCTAssertEqual(WhatsNewGate.atLaunch(current: "1.2", notes: notes, isExistingUser: true, canShow: true, defaults: defaults).map(\.version), ["1.2"])
    }

    /// An update launch where something else is showing still records the version: no card later.
    func testHiddenUpdateLaunchIsStillRecorded() {
        let notes = ["1.2", "1.1"].map(entry)
        defaults.set("1.1", forKey: WhatsNewGate.lastSeenKey)
        XCTAssertEqual(WhatsNewGate.atLaunch(current: "1.2", notes: notes, isExistingUser: true, canShow: false, defaults: defaults), [])
        XCTAssertEqual(defaults.string(forKey: WhatsNewGate.lastSeenKey), "1.2")
    }

    func testUserFromBeforeWhatsNewSeesCurrentVersionOnly() {
        let notes = ["1.1", "1.0"].map(entry)
        XCTAssertEqual(WhatsNewGate.entriesToShow(current: "1.1", notes: notes, isExistingUser: true, defaults: defaults).map(\.version), ["1.1"])
    }

    func testAtMostThreeVersionsAndNumericOrder() throws {
        let data = Data(#"{"1.9":{"title":"a","bullets":[]},"1.10":{"title":"b","bullets":[]},"1.2":{"title":"c","bullets":[]},"1.3":{"title":"d","bullets":[]},"2.0":{"title":"e","bullets":[]}}"#.utf8)
        let notes = try WhatsNewNotes.load(data)
        XCTAssertEqual(notes.map(\.version), ["2.0", "1.10", "1.9", "1.3", "1.2"])
        defaults.set("1.0", forKey: WhatsNewGate.lastSeenKey)
        XCTAssertEqual(WhatsNewGate.entriesToShow(current: "1.10", notes: notes, isExistingUser: true, defaults: defaults).map(\.version), ["1.10", "1.9", "1.3"])
    }

    func testBundledNotesCoverThisVersion() throws {
        let notes = try WhatsNewNotes.load(Data(contentsOf: root.appendingPathComponent("Resources/WhatsNew.json")))
        let plist = try XCTUnwrap(NSDictionary(contentsOf: try infoPlist()))
        let version = try XCTUnwrap(plist["CFBundleShortVersionString"] as? String)
        let current = try XCTUnwrap(notes.first { $0.version == version }, "Resources/WhatsNew.json needs an entry for \(version)")
        XCTAssertTrue((3...6).contains(current.bullets.count), "3 to 6 bullets")
        for b in notes.flatMap(\.bullets) {
            XCTAssertNotNil(NSImage(systemSymbolName: b.symbol, accessibilityDescription: nil), "Unknown SF Symbol \(b.symbol)")
            XCTAssertFalse(b.text.isEmpty)
        }
    }

    func testRendersOffscreen() throws {
        let notes = try WhatsNewNotes.load(Data(contentsOf: root.appendingPathComponent("Resources/WhatsNew.json")))
        let plist = try XCTUnwrap(NSDictionary(contentsOf: try infoPlist()))
        let name = plist["CFBundleDisplayName"] as? String ?? "App"
        let icon = ["Support/AppIcon.png", "Resources/AppIcon.png"].lazy
            .compactMap { NSImage(contentsOf: self.root.appendingPathComponent($0)) }.first
        let folder = ProcessInfo.processInfo.environment["WHATSNEW_RENDER_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("WhatsNew-\(UUID().uuidString)")
        let files = try WhatsNewRenderer.render(Array(notes.prefix(1)), appName: name, icon: icon, to: folder,
                                                prefix: "\(name.replacingOccurrences(of: " ", with: ""))-whats-new")
        for file in files {
            let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
            XCTAssertEqual(image.pixelsWide, Int(WhatsNewWindow.width) * 2)
            XCTAssertGreaterThan(image.pixelsHigh, 400)
        }
    }

    private func infoPlist() throws -> URL {
        try XCTUnwrap(["Support/Info.plist", "Resources/Info.plist", "Info.plist"].lazy
            .map { self.root.appendingPathComponent($0) }.first { FileManager.default.fileExists(atPath: $0.path) })
    }
}
