import XCTest
@testable import CalendarAutopilot

/// The first-run tutorial: when it shows, what each page says, and offscreen renders.
/// Set TUTORIAL_RENDER_DIR to keep the PNGs for review.
@MainActor
final class TutorialTests: XCTestCase {
    private var defaults: UserDefaults!
    private let suite = "TutorialTests-\(UUID().uuidString)"

    override func setUp() async throws {
        defaults = UserDefaults(suiteName: suite)
    }

    override func tearDown() async throws {
        defaults.removePersistentDomain(forName: suite)
    }

    func testNewUserSeesItOnceOnly() {
        XCTAssertTrue(TutorialGate.showAtLaunch(isExistingUser: false, defaults: defaults))
        TutorialGate.markSeen(defaults)
        XCTAssertFalse(TutorialGate.showAtLaunch(isExistingUser: false, defaults: defaults))
    }

    func testExistingUserNeverGetsItForced() {
        XCTAssertFalse(TutorialGate.showAtLaunch(isExistingUser: true, defaults: defaults))
        // Marked seen, so it stays off even if the existing-user signal goes away later
        // (for example the settings being removed).
        XCTAssertFalse(TutorialGate.showAtLaunch(isExistingUser: false, defaults: defaults))
    }

    func testSavedPreferencesCountAsExistingUser() {
        XCTAssertFalse(TutorialGate.hadPreferences(bundleID: suite, defaults: defaults))
        defaults.set(false, forKey: "showMenuBarIcon")
        XCTAssertTrue(TutorialGate.hadPreferences(bundleID: suite, defaults: defaults))
        XCTAssertFalse(TutorialGate.hadPreferences(bundleID: nil, defaults: defaults))
    }

    func testPagesAreShortAndLabelled() {
        let tour = CalendarTutorial.make(beforeSetup: true)
        XCTAssertGreaterThanOrEqual(tour.pages.count, 5)
        for page in tour.pages {
            XCTAssertLessThanOrEqual(page.title.split(separator: " ").count, 4, page.title)
            let sentences = page.body.split(whereSeparator: { ".!?".contains($0) })
                .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
            XCTAssertTrue((1...2).contains(sentences.count), "\(page.title): \(sentences.count) sentences")
            XCTAssertFalse(page.pictureLabel.isEmpty, page.title)
        }
        XCTAssertEqual(tour.finishTitle, "Set Up")
        XCTAssertEqual(CalendarTutorial.make(beforeSetup: false).finishTitle, "Done")
    }

    func testEveryPageRendersOffscreen() throws {
        let tour = CalendarTutorial.make(beforeSetup: true)
        let folder = ProcessInfo.processInfo.environment["TUTORIAL_RENDER_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.temporaryDirectory.appendingPathComponent("CalendarTutorial-\(UUID().uuidString)")
        let files = try TutorialRenderer.render(tour, to: folder)
        XCTAssertEqual(files.count, tour.pages.count * 2)
        for file in files {
            let image = try XCTUnwrap(NSBitmapImageRep(data: Data(contentsOf: file)))
            XCTAssertEqual(image.pixelsWide, Int(TutorialWindow.size.width) * 2, file.lastPathComponent)
            XCTAssertEqual(image.pixelsHigh, Int(TutorialWindow.size.height) * 2, file.lastPathComponent)
        }
    }
}
