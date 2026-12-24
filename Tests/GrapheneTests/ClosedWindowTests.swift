import XCTest
@testable import Graphene

@MainActor
final class ClosedWindowTests: XCTestCase {
    private var root: URL!
    override func setUp() async throws { root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString) }
    override func tearDown() async throws { try? FileManager.default.removeItem(at: root) }

    /// What the window observer does as a window closes.
    private func close(_ state: AppState, frame: CGRect? = nil) {
        state.recordClosedWindow(frame: frame)
        state.activeTabID = nil
    }

    func testClosedWindowComesBackWithItsTabSpaceAndSplit() throws {
        let app = AppState(directory: root)
        let work = app.spaces.last!.id
        let second = AppState(sharing: app)
        second.selectSpace(work)
        let page = second.activeTab!, side = second.newTab()
        page.url = URL(string: "https://example.org/a"); side.url = URL(string: "https://example.org/b")
        second.activate(page.id); second.openSplit(side.id)
        second.show(.vault)
        close(second, frame: CGRect(x: 40, y: 60, width: 1100, height: 700))
        XCTAssertTrue(app.canReopenClosedWindow)
        XCTAssertEqual(app.library.closedWindows.last?.frame, CGRect(x: 40, y: 60, width: 1100, height: 700))

        let closed = try XCTUnwrap(app.library.closedWindows.popLast())
        let reopened = AppState(sharing: app)
        let placeholder = reopened.activeTabID
        reopened.restoreWindow(closed)
        XCTAssertEqual(reopened.activeSpaceID, work)
        XCTAssertEqual(reopened.activeTabID, page.id)
        XCTAssertEqual(reopened.activeSplit?.tabIDs.sorted(), [page.id, side.id].sorted(), "The split comes back with its tab")
        XCTAssertEqual(reopened.activeSurface, .vault)
        XCTAssertFalse(app.tabs.contains { $0.id == placeholder }, "The new window's blank tab is dropped")
        XCTAssertFalse(app.canReopenClosedWindow)
    }

    func testATabAnotherWindowNowShowsIsNotTaken() throws {
        let app = AppState(directory: root)
        let second = AppState(sharing: app)
        let page = second.activeTab!
        page.url = URL(string: "https://example.org/a")
        close(second)
        app.activate(page.id)
        let reopened = AppState(sharing: app)
        reopened.restoreWindow(try XCTUnwrap(app.library.closedWindows.popLast()))
        XCTAssertEqual(app.activeTabID, page.id, "The window showing it keeps it")
        XCTAssertNotEqual(reopened.activeTabID, page.id)
        XCTAssertNil(reopened.activeTab?.url, "The reopened window shows a blank tab instead")
    }

    func testATabClosedSinceComesBackFromTheArchive() throws {
        let app = AppState(directory: root)
        let second = AppState(sharing: app)
        let page = second.activeTab!
        page.url = URL(string: "https://example.org/closed-since")
        close(second)
        app.closeTab(page.id, announce: false)
        XCTAssertFalse(app.tabs.contains { $0.id == page.id })
        let archived = app.archivedTabs.count
        let reopened = AppState(sharing: app)
        reopened.restoreWindow(try XCTUnwrap(app.library.closedWindows.popLast()))
        XCTAssertEqual(reopened.activeTab?.url, URL(string: "https://example.org/closed-since"))
        XCTAssertEqual(app.archivedTabs.count, archived - 1)
    }

    func testPrivateWindowsLeaveNoRecordAndTheListIsCapped() {
        let app = AppState(directory: root)
        let incognito = AppState(privateMode: true)
        close(incognito)
        XCTAssertTrue(incognito.library.closedWindows.isEmpty)
        XCTAssertFalse(incognito.canReopenClosedWindow)
        for _ in 0..<(ClosedWindow.limit + 3) { close(AppState(sharing: app)) }
        XCTAssertEqual(app.library.closedWindows.count, ClosedWindow.limit)
    }

    func testReopenWindowIsAMenuCommandWithItsOwnShortcut() {
        let app = AppState(directory: root)
        XCTAssertEqual(app.allCommandActions.first { $0.id == "reopen-window" }?.enabled, false)
        close(AppState(sharing: app))
        let action = app.allCommandActions.first { $0.id == "reopen-window" }
        XCTAssertEqual(action?.enabled, true, "The command table rebuilds when a window closes")
        XCTAssertEqual(action?.hint, "⌥⇧⌘T")
        let shortcut = CommandShortcut(key: "t", command: true, option: true, shift: true)
        XCTAssertEqual(app.commandIDs(for: shortcut), ["reopen-window"])
    }
}
