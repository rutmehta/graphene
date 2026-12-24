import Foundation
import CoreGraphics

/// A browser window closed during this launch, kept so Reopen Closed Window can put it back.
/// Tabs outlive windows (they live in the shared `BrowserLibrary`), so the record holds only
/// what the window itself showed: its space, its tab (and with it that tab's split), its
/// surface and its frame. Records are not saved across launches.
struct ClosedWindow: Equatable {
    var spaceID: UUID
    var tabID: UUID?
    var surface: Surface
    var frame: CGRect?
    /// Older records are dropped past this many.
    static let limit = 10
}

extension AppState {
    /// Called as this window closes. Private windows leave no record: their tabs are gone.
    func recordClosedWindow(frame: CGRect?) {
        guard !isPrivate else { return }
        library.closedWindows.append(ClosedWindow(spaceID: activeSpaceID, tabID: activeTabID, surface: activeSurface, frame: frame))
        if library.closedWindows.count > ClosedWindow.limit {
            library.closedWindows.removeFirst(library.closedWindows.count - ClosedWindow.limit)
        }
    }

    var canReopenClosedWindow: Bool { !isPrivate && !library.closedWindows.isEmpty }

    /// Reopen Closed Window (⌥⇧⌘T): the most recently closed window, in a new window.
    func reopenClosedWindow() {
        guard canReopenClosedWindow, let closed = library.closedWindows.popLast() else { return }
        BrowserWindows.reopen(closed, sharing: self)
    }

    /// Puts a closed window's presentation onto this window, which has just opened with a blank
    /// tab. The closed window's tab comes back when it is still open and no other window shows
    /// it (taking it would leave a hole there), or from the archive when it was closed since.
    /// Otherwise the window keeps a blank tab in the closed window's space.
    func restoreWindow(_ closed: ClosedWindow) {
        var blank = activeTabID
        if closed.spaceID != activeSpaceID, spaces.contains(where: { $0.id == closed.spaceID }) {
            activeSpaceID = closed.spaceID
            let fresh = newTab()
            removeBlankTab(blank)
            blank = fresh.id
        }
        if let id = closed.tabID {
            let shownElsewhere = library.states.contains { state in
                state !== self && (state.activeSplit?.tabIDs ?? state.activeTabID.map { [$0] } ?? []).contains(id)
            }
            if tabs.contains(where: { $0.id == id }) {
                if !shownElsewhere { activate(id) }
            } else if let archiveID = archivedTabs.last(where: { $0.id == id })?.archiveID {
                restoreArchive(archiveID)
            }
        }
        if activeTabID != blank { removeBlankTab(blank) }
        if closed.surface != .web { show(closed.surface) }
    }

    /// Drops the placeholder tab a new window opened with, if it is still an unused blank.
    private func removeBlankTab(_ id: UUID?) {
        guard let id, id != activeTabID, let tab = tabs.first(where: { $0.id == id }), tab.url == nil,
              !displayedTabIDs.contains(id) else { return }
        tabs.removeAll { $0.id == id }
    }
}
