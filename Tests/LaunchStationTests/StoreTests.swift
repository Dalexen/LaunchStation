import AppKit
import Foundation
import LaunchStationCore
import Testing
@testable import LaunchStation

/// Drives the store the way the launcher's drag gesture does, with the real hover delays.
@MainActor @Suite(.serialized) struct StoreTests {
    let directory = FileManager.default.temporaryDirectory.appending(path: "LaunchStationTests-" + UUID().uuidString)
    let grid = GridMetrics(frame: CGRect(x: 100, y: 100, width: 400, height: 300), columns: 4, rows: 3)
    let width: CGFloat = 600

    private func makeStore(_ ids: String = "abcdefghijklmnop") -> Store {
        let store = Store(directory: directory)
        store.preferences.grid = GridSize(columns: 4, rows: 3)
        store.update(installed: ids.map { AppRecord(id: String($0), name: String($0)) })
        return store
    }
    private func text(_ layout: Layout) -> [String] {
        layout.pages.map { $0.map { $0.isFolder ? "[" + $0.appIDs.joined() + "]" : $0.appIDs[0] }.joined() }
    }
    private func hover(_ store: Store, _ point: CGPoint) { store.dragOverGrid(at: point, grid: grid, iconSize: 64, width: width) }
    private func pause(_ seconds: Double) async { try? await Task.sleep(for: .seconds(seconds)) }
    /// Waits for hover delays to act. On a busy Mac they can run late, so poll instead of sleeping a fixed time.
    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { await pause(0.05) }
    }
    private func corner(_ slot: Int) -> CGPoint { let c = grid.center(slot); return CGPoint(x: c.x - 40, y: c.y - 40) }

    @Test func quickDropMoves() {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, grid.center(2))
        store.endDrag()
        #expect(text(store.layout) == ["bcadefghijkl", "mnop"])
        #expect(store.drag == nil)
    }

    @Test func unhidingAllRestoresTheOriginalOrder() {
        let store = makeStore("abcdef")
        for id in ["b", "c", "e"] { store.hide(id) }
        store.unhideAll()
        #expect(text(store.layout) == ["abcdef"])
    }

    @Test func pageKeysLeaveTheGridAloneBehindAFolder() {
        let store = makeStore()
        store.openFolderID = "any"
        store.turnPage(1)
        #expect(store.page == 0)
    }

    @Test func hoverReordersLive() async {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, corner(3))
        await until { store.shown != store.layout }
        #expect(text(store.shown)[0] == "bcdaefghijkl")
        #expect(text(store.layout)[0] == "abcdefghijkl", "nothing is saved until the drop")
        store.cancelDrag()
        #expect(text(store.shown)[0] == "abcdefghijkl")
    }

    @Test func holdingOverAnAppMakesAFolder() async {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, grid.center(2))
        await until { store.dropTarget != nil }
        #expect(store.dropTarget == "app:c")
        store.endDrag()
        #expect(text(store.layout) == ["b[ca]defghijkl", "mnop"])
        #expect(store.openFolder?.apps == ["c", "a"], "the new folder opens")
    }

    @Test func movingAwayCancelsTheFolder() async {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, grid.center(2))
        await until { store.dropTarget != nil }
        hover(store, corner(5))
        #expect(store.dropTarget == nil)
        store.endDrag()
        #expect(!store.layout.pages.joined().contains { $0.isFolder })
    }

    @Test func edgeTurnsThePageAndCanAddOne() async {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, CGPoint(x: 595, y: 200))
        await until { store.page == 1 }
        #expect(store.page == 1)
        hover(store, CGPoint(x: 596, y: 200))
        await until { store.page == 2 }
        #expect(store.page == 2)
        hover(store, CGPoint(x: 597, y: 200))
        await pause(0.8)
        #expect(store.page == 2, "only one new page")
        store.endDrag()
        #expect(text(store.layout) == ["bcdefghijkl", "mnop", "a"])
        #expect(store.page == 2)
    }

    @Test func dragOutOfFolder() async throws {
        let store = makeStore()
        store.beginDrag(.app("a"), at: grid.center(0))
        hover(store, grid.center(1)); await until { store.dropTarget != nil }; store.endDrag()
        store.beginDrag(.app("c"), at: grid.center(1))
        hover(store, grid.center(0)); await until { store.dropTarget != nil }; store.endDrag()
        let folder = try #require(store.openFolder ?? store.layout.pages[0].compactMap { if case .folder(let f) = $0 { f } else { nil } }.first)
        #expect(folder.apps == ["b", "a", "c"])

        store.openFolderID = folder.id
        store.beginDrag(.app("a"), folderID: folder.id, at: grid.center(1))
        store.dragOverFolder(at: CGPoint(x: 20, y: 20), grid: grid, panel: grid.frame)
        await until { store.openFolderID == nil }
        #expect(store.openFolderID == nil && store.drag?.folderID == nil)
        hover(store, corner(0))
        store.endDrag()
        #expect(text(store.layout)[0].hasPrefix("a[bc]"))
    }

    @Test func reorderInsideFolder() async throws {
        let store = makeStore("abcd")
        store.importForTest(Layout(pages: [[.folder(Folder(id: "f", name: "F", apps: ["a", "b", "c", "d"]))]]))
        store.openFolderID = "f"
        store.beginDrag(.app("a"), folderID: "f", at: grid.center(0))
        store.dragOverFolder(at: grid.center(3), grid: grid, panel: grid.frame)
        await until { store.shown != store.layout }
        store.endDrag()
        #expect(store.layout.folder("f")?.apps == ["b", "c", "d", "a"])
        #expect(store.openFolderID == "f", "the folder stays open")
    }

    @Test func resizingTheGridAndBackChangesNothing() {
        let store = makeStore()
        let before = store.layout
        store.preferences.grid = GridSize(columns: 4, rows: 4)
        store.preferences.grid = GridSize(columns: 5, rows: 6)
        store.preferences.grid = GridSize(columns: 4, rows: 3)
        #expect(store.layout == before)
    }

    @Test func savesAndReloads() {
        let store = makeStore()
        store.hide("b")
        store.preferences.theme.style = .tinted
        store.saveNow()
        let again = Store(directory: directory)
        #expect(again.layout == store.layout)
        #expect(again.preferences == store.preferences)
    }

    @Test func damagedLayoutIsKeptAside() throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not json".utf8).write(to: directory.appending(path: "layout.json"))
        let store = makeStore("abc")
        store.saveNow()
        #expect(text(store.layout) == ["abc"])
        #expect(FileManager.default.fileExists(atPath: directory.appending(path: "layout.json.damaged").path))
    }

    @Test func exportThenImport() throws {
        let store = makeStore()
        store.hide("c")
        store.preferences.theme.style = .clear
        let data = try store.exportData(), saved = store.layout
        store.resetLayout()
        store.preferences.theme.style = .dark
        store.preferences.grid = GridSize(columns: 8, rows: 4)
        #expect(try store.importData(data).isEmpty)
        #expect(store.layout == saved)
        #expect(store.preferences.theme.style == .clear && store.preferences.grid.columns == 4)
    }

    @Test func hiddenAppsInSearch() {
        let store = makeStore()
        store.hide("c")
        store.query = "c"
        #expect(store.results.isEmpty)
        store.preferences.searchHidden = true
        #expect(store.results.map(\.id) == ["c"])
    }

    @Test func arrowKeysCrossPages() {
        let store = makeStore()
        store.moveSelection(.right, folderColumns: 4)
        #expect(store.selection == "app:a")
        store.moveSelection(.down, folderColumns: 4)
        #expect(store.selection == "app:e")
        for _ in 0..<4 { store.moveSelection(.right, folderColumns: 4) }
        #expect(store.page == 1 && store.selection == "app:m")
        store.moveSelection(.left, folderColumns: 4)
        #expect(store.page == 0 && store.selection == "app:d")
    }

    @Test func clearIconsAreTranslucent() async throws {
        let request = IconRequest(path: "/System/Applications/Calculator.app", stamp: 0, look: IconLook(kind: .clear, dark: false), pixels: 128)
        let image = try #require(await IconProvider.shared.image(request))
        let bitmap = NSBitmapImageRep(cgImage: image)
        let backdrop = try #require(bitmap.colorAt(x: 24, y: 64))
        #expect((0.1...0.7).contains(backdrop.alphaComponent))
    }
}
