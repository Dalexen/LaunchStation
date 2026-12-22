import AppKit
import LaunchStationCore
import SwiftUI
import Testing
@testable import LaunchStation

/// Sends real mouse events to the real launcher view, in a window placed off screen.
@MainActor @Suite(.serialized) final class MouseTests {
    let store: Store
    let window: NSWindow
    let size = CGSize(width: 1120, height: 740)
    var opened: [String] = []

    init() async {
        NSApplication.shared.setActivationPolicy(.prohibited)
        store = Store(directory: FileManager.default.temporaryDirectory.appending(path: "LaunchStationTests-" + UUID().uuidString))
        store.preferences.grid = GridSize(columns: 4, rows: 3)
        store.update(installed: "abcdefghijklmnop".map { AppRecord(id: String($0), name: String($0)) })
        window = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: size.width, height: size.height), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: LauncherView(store: store))
        window.setFrame(CGRect(origin: CGPoint(x: -6000, y: -6000), size: size), display: true)
        window.orderFrontRegardless()
        store.isShown = true
        store.open = { [weak self] in self?.opened.append($0) }
        // The first draw in a process can take seconds on a busy Mac, and clicks before it are lost.
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        await IconProvider.shared.image(IconRequest(path: "/System/Applications/Notes.app", stamp: 0, look: store.look, pixels: 64)).map { _ in }
        await pause(0.5)
    }

    deinit { MainActor.assumeIsolated { window.close() } }

    func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    func until(_ condition: () -> Bool) async { for _ in 0..<100 where !condition() { await pause(0.05) } }
    var metrics: LauncherMetrics { LauncherMetrics(size: size, preferences: store.preferences) }
    func slot(_ index: Int) -> CGPoint { metrics.grid.center(index) }

    func send(_ type: NSEvent.EventType, _ point: CGPoint) {
        // Window coordinates run from the bottom.
        let location = CGPoint(x: point.x, y: size.height - point.y)
        let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: type == .leftMouseUp ? 0 : 1)!
        // The launcher sees clicks before its buttons do.
        store.noteMouse(event)
        window.sendEvent(event)
    }
    func click(_ point: CGPoint) async {
        send(.leftMouseDown, point); await pause(0.05); send(.leftMouseUp, point); await pause(0.25)
    }
    func drag(_ from: CGPoint, _ to: CGPoint, hold: () -> Bool = { true }) async {
        send(.leftMouseDown, from); await pause(0.03)
        for step in 1...6 {
            let t = CGFloat(step) / 6
            send(.leftMouseDragged, CGPoint(x: from.x + (to.x - from.x) * t, y: from.y + (to.y - from.y) * t))
            await pause(0.015)
        }
        await until(hold)
        send(.leftMouseUp, to); await pause(0.25)
    }

    @Test func clickOpensApp() async {
        await click(slot(1))
        await until { !self.opened.isEmpty }
        #expect(opened == ["b"])
    }

    @Test func swipingFromAnAppTurnsThePageAndNothingElse() async {
        await drag(slot(2), CGPoint(x: slot(2).x - 700, y: slot(2).y))
        #expect(store.page == 1)
        #expect(store.layout.pages[0].prefix(3).map(\.id) == ["app:a", "app:b", "app:c"], "apps only move after holding one down")
        #expect(opened.isEmpty)
        await drag(slot(0), CGPoint(x: slot(0).x + 40, y: slot(0).y))
        #expect(opened.isEmpty, "a swipe too short to turn the page doesn't open the app under it")
    }

    @Test func holdThenDragMovesInOneGo() async {
        send(.leftMouseDown, slot(0))
        await until { store.isEditing }
        for step in 1...6 {
            send(.leftMouseDragged, CGPoint(x: slot(0).x + (slot(2).x - slot(0).x) * CGFloat(step) / 6, y: slot(0).y))
            await pause(0.015)
        }
        send(.leftMouseUp, slot(2)); await pause(0.25)
        #expect(store.layout.pages[0].prefix(3).map(\.id) == ["app:b", "app:c", "app:a"])
        #expect(opened.isEmpty)
    }

    @Test func dragMovesWithoutOpening() async {
        store.isEditing = true
        await pause(0.4)
        await drag(slot(0), slot(2))
        #expect(store.layout.pages[0].prefix(3).map(\.id) == ["app:b", "app:c", "app:a"])
        #expect(opened.isEmpty)
        store.isEditing = false
        await pause(0.4)
        await click(slot(0))
        #expect(opened == ["b"], "clicking works after a drag")
    }

    @Test func folderFromStartToFinish() async throws {
        store.isEditing = true
        await pause(0.4)
        await drag(slot(0), slot(2)) { self.store.dropTarget != nil }
        let folder = try #require(store.openFolder)
        #expect(folder.apps == ["c", "a"])
        store.isEditing = false
        await pause(0.4)
        await click(metrics.folder(count: 2).grid.center(1))
        #expect(opened == ["a"], "apps open from inside a folder")

        await click(CGPoint(x: 20, y: 720))
        #expect(store.openFolderID == nil, "clicking outside closes the folder")
        await pause(0.3)
        await click(slot(1))
        #expect(store.openFolderID == folder.id, "clicking a folder opens it")

        store.isEditing = true
        await pause(0.4)
        await drag(metrics.folder(count: 2).grid.center(0), CGPoint(x: slot(8).x, y: slot(8).y)) { self.store.drag?.folderID == nil && self.store.drag != nil }
        #expect(store.openFolderID == nil)
        #expect(!store.layout.pages.joined().contains { $0.isFolder })
        #expect(Set(store.layout.placedApps).count == 16)
    }

    @Test func longPressEditsAndDoesNotOpen() async {
        send(.leftMouseDown, slot(0))
        await until { store.isEditing }
        send(.leftMouseUp, slot(0))
        await pause(0.2)
        #expect(store.isEditing)
        await click(slot(1))
        #expect(opened.isEmpty, "apps don't open while editing")
        let badge = CGPoint(x: slot(0).x - metrics.icon * 0.38, y: slot(0).y - metrics.icon * 0.5 + 4)
        await click(badge)
        #expect(store.layout.hidden == ["a"])
    }

    @Test func draggingEmptySpaceTurnsThePage() async {
        store.page = 1
        await pause(0.5)
        await drag(CGPoint(x: slot(9).x, y: slot(9).y), CGPoint(x: slot(9).x + 700, y: slot(9).y))
        #expect(store.page == 0)
    }

    @Test func customizePanelBlocksTheGrid() async {
        store.isCustomizing = true
        await pause(0.4)
        await click(slot(1))
        #expect(opened.isEmpty)
        #expect(!store.isCustomizing, "clicking outside closes the panel")
    }

    @Test func clickingEmptySpaceClosesTheLauncher() async {
        var closed = 0
        store.backgroundClicked = { closed += 1 }
        let between = CGPoint(x: (slot(0).x + slot(1).x) / 2, y: slot(0).y)
        for point in [between, CGPoint(x: 12, y: 300), CGPoint(x: 560, y: 715), CGPoint(x: 300, y: 30)] {
            closed = 0
            await click(point)
            #expect(closed == 1, "\(point)")
        }
        store.query = "d"
        await pause(0.4)
        closed = 0
        await click(between)
        #expect(closed == 1, "beside a search result")
        store.query = ""
        store.isEditing = true
        await pause(0.4)
        closed = 0
        await click(between)
        #expect(closed == 0 && !store.isEditing, "the first click only ends editing")
        #expect(opened.isEmpty)
    }

    @Test func aClickOnlyOpensTheAppThatWasUnderIt() async {
        store.turnPage(1)
        await pause(0.06)
        await click(slot(0))
        #expect(opened.isEmpty, "the page is still sliding")
        await pause(0.6)
        await click(slot(0))
        #expect(opened == ["m"])

        opened = []
        store.isShown = false
        await click(slot(1))
        #expect(opened.isEmpty, "the launcher is closing")
        store.isShown = true
        await pause(0.05)
        await click(slot(1))
        #expect(opened.isEmpty, "icons are still zooming in")
        await pause(0.4)
        store.clicks.hand(isDown: true, at: store.now)
        await click(slot(1))
        #expect(opened.isEmpty, "four fingers are on the trackpad")
        store.clicks.hand(isDown: false, at: store.now)
        await pause(0.45)
        await click(slot(1))
        #expect(opened == ["n"])
    }

    @Test func pressingOneAppAndLettingGoElsewhereOpensNothing() async {
        store.query = "a"
        await pause(0.4)
        send(.leftMouseDown, slot(0)); await pause(0.03)
        send(.leftMouseDragged, CGPoint(x: slot(0).x + 25, y: slot(0).y)); await pause(0.03)
        send(.leftMouseUp, CGPoint(x: slot(0).x + 25, y: slot(0).y)); await pause(0.25)
        #expect(opened.isEmpty)
    }

    @Test func searchResultsOpen() async {
        store.query = "d"
        await pause(0.4)
        await click(slot(0))
        #expect(opened == ["d"])
    }
}
