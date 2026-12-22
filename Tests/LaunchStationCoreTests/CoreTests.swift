import Foundation
import Testing
@testable import LaunchStationCore

private func app(_ id: String, _ name: String? = nil, bundle: String? = nil) -> AppRecord {
    AppRecord(id: id, name: name ?? id, bundleID: bundle)
}
private func apps(_ ids: String) -> [AppRecord] { ids.map { app(String($0)) } }
private func page(_ ids: String) -> [LayoutItem] { ids.map { .app(String($0)) } }
/// "ab[cd]" style text for a page.
private func text(_ layout: Layout) -> [String] {
    layout.pages.map { $0.map { $0.isFolder ? "[" + $0.appIDs.joined() + "]" : $0.appIDs[0] }.joined() }
}

@Suite struct LayoutTests {
    @Test func initialGroupsUtilitiesAndPaginates() {
        let list = apps("cab") + [app("/System/Applications/Utilities/Y.app", "Y"), app("/System/Applications/Utilities/X.app", "X")]
        let layout = Layout.initial(for: list, capacity: 3)
        #expect(layout.pages.map(\.count) == [3, 1])
        #expect(layout.pages[0].flatMap(\.appIDs) == ["a", "b", "c"])
        #expect(layout.pages[1][0].appIDs.map { $0.suffix(5) } == ["X.app", "Y.app"])
    }

    @Test func overflowCascades() {
        var layout = Layout(pages: [page("abcd"), page("ef"), page("g")])
        layout.normalize(capacity: 2)
        #expect(text(layout) == ["ab", "cd", "ef", "g"])
    }

    @Test func newAppsGoLast() {
        var layout = Layout(pages: [page("ab"), page("c")])
        layout.reconcile(installed: apps("abcde"), capacity: 2)
        #expect(text(layout) == ["ab", "cd", "e"])
    }

    @Test func updatedAppReturnsToItsPlace() {
        let original = Layout(pages: [page("abc"), page("de")])
        var layout = original
        layout.reconcile(installed: apps("acde"), capacity: 3)
        #expect(text(layout) == ["ac", "de"])
        layout.reconcile(installed: apps("abcde"), capacity: 3)
        #expect(layout == original)
    }

    @Test func severalMissingAppsReturnInOrder() {
        let original = Layout(pages: [page("abcdef")])
        var layout = original
        layout.reconcile(installed: apps("af"), capacity: 6)
        layout.reconcile(installed: apps("abcdef"), capacity: 6)
        #expect(Set(layout.placedApps) == Set(original.placedApps))
        #expect(layout.slots.isEmpty)
    }

    @Test func emptyScanIsIgnored() {
        var layout = Layout(pages: [page("abc")])
        layout.reconcile(installed: [], capacity: 3)
        #expect(text(layout) == ["abc"])
    }

    @Test func hideAndUnhideInFolder() {
        let original = Layout(pages: [[.app("a"), .folder(Folder(id: "f", name: "F", apps: ["b", "c", "d"]))]])
        var layout = original
        layout.hide(app: "c", capacity: 9)
        #expect(text(layout) == ["a[bd]"])
        #expect(layout.hidden == ["c"])
        layout.reconcile(installed: apps("abcd"), capacity: 9)
        #expect(text(layout) == ["a[bd]"], "a hidden app must not come back on rescan")
        layout.unhide(app: "c", capacity: 9)
        #expect(layout == original)
    }

    @Test func hidingEverythingIsRecoverable() {
        var layout = Layout(pages: [page("a")])
        layout.hide(app: "a", capacity: 4)
        #expect(layout.pages == [[]])
        layout.unhide(app: "a", capacity: 4)
        #expect(text(layout) == ["a"])
    }

    @Test func moveAcrossPages() throws {
        let layout = Layout(pages: [page("abc"), page("def")])
        let (base, item) = try #require(layout.lifting(itemID: "app:a"))
        #expect(text(base.inserting(item, page: 1, index: 1, capacity: 3)) == ["bc", "dae", "f"])
        #expect(text(base.inserting(item, page: 1, index: 9, capacity: 3)) == ["bc", "dea", "f"])
        #expect(text(base.inserting(item, page: 2, index: 0, capacity: 3)) == ["bc", "def", "a"])
        #expect(text(base.inserting(item, page: 0, index: 0, capacity: 3)) == text(layout))
    }

    @Test func combineAndExtract() throws {
        let layout = Layout(pages: [page("abc")])
        let (base, _) = try #require(layout.lifting(itemID: "app:a"))
        let grouped = try #require(base.combining(app: "a", onto: "app:c", folderName: "New", newID: "f"))
        #expect(text(grouped) == ["b[ca]"])
        let (out, item) = try #require(grouped.lifting(app: "a", fromFolder: "f"))
        #expect(text(out) == ["bc"], "a folder with one app left becomes the app")
        #expect(item == .app("a"))
        #expect(base.combining(app: "c", onto: "app:c", folderName: "x") == nil)
    }

    @Test func ungroupKeepsPlace() {
        var layout = Layout(pages: [[.app("a"), .folder(Folder(id: "f", name: "F", apps: ["b", "c"])), .app("d")]])
        layout.ungroup(folder: "f", capacity: 3)
        #expect(text(layout) == ["abc", "d"])
    }

    @Test func randomEditsNeverLoseOrDuplicateApps() {
        var rng = SystemRandomNumberGenerator()
        let all = (0..<40).map { app("app\($0)") }
        let ids = all.map(\.id).sorted()
        var layout = Layout.initial(for: all, capacity: 6)
        for _ in 0..<3000 {
            let cap = Int.random(in: 3...9, using: &rng)
            switch Int.random(in: 0..<7, using: &rng) {
            case 0: layout.hide(app: ids.randomElement()!, capacity: cap)
            case 1: if let id = layout.hidden.randomElement() { layout.unhide(app: id, capacity: cap) }
            case 2:
                if let item = layout.pages.joined().randomElement(), let (base, lifted) = layout.lifting(itemID: item.id) {
                    layout = base.inserting(lifted, page: .random(in: 0...base.pages.count), index: .random(in: 0...9), capacity: cap)
                }
            case 3:
                if let item = layout.pages.joined().filter({ !$0.isFolder }).randomElement(), let (base, _) = layout.lifting(itemID: item.id),
                   let target = base.pages.joined().randomElement() {
                    layout = base.combining(app: item.appIDs[0], onto: target.id, folderName: "F") ?? layout
                }
            case 4:
                if case .folder(let f)? = layout.pages.joined().filter(\.isFolder).randomElement(),
                   let (base, lifted) = layout.lifting(app: f.apps.randomElement()!, fromFolder: f.id) {
                    layout = base.inserting(lifted, page: 0, index: 0, capacity: cap)
                }
            case 5: layout.reconcile(installed: all.filter { _ in .random(in: 0..<10, using: &rng) > 0 }, capacity: cap)
            default: if let f = layout.pages.joined().first(where: \.isFolder), case .folder(let folder) = f { layout.ungroup(folder: folder.id, capacity: cap) }
            }
            layout.normalize(capacity: cap)
            #expect(layout.pages.allSatisfy { $0.count <= cap })
            var check = layout
            check.reconcile(installed: all, capacity: cap)
            #expect((check.placedApps + check.hidden).sorted() == ids)
        }
    }
}

@Suite struct DocumentTests {
    let grid = GridSize(columns: 4, rows: 3)

    @Test func roundTrip() throws {
        let list = apps("abcd")
        var layout = Layout(pages: [[.app("b"), .folder(Folder(id: "f", name: "Fün", apps: ["a", "c"]))], page("d")])
        layout.hide(app: "d", capacity: 12)
        var theme = IconTheme(); theme.style = .tinted; theme.hue = 0.3
        let data = try LayoutDocument(layout: layout, installed: list, grid: grid, theme: theme).encoded()
        let back = try LayoutDocument.decode(data)
        let result = back.resolved(installed: list)
        #expect(result.layout == layout)
        #expect(result.missing.isEmpty)
        #expect(back.theme == theme && back.grid == grid)
    }

    @Test func findsMovedAppsAndReportsMissing() throws {
        let old = [app("/A.app", "A", bundle: "x.a"), app("/B.app", "Bee", bundle: "x.b")]
        let layout = Layout(pages: [[.app("/B.app"), .app("/A.app")]])
        let doc = LayoutDocument(layout: layout, installed: old, grid: grid, theme: IconTheme())
        let result = doc.resolved(installed: [app("/new/A.app", "A", bundle: "x.a"), app("/C.app", "C")])
        #expect(result.layout.placedApps == ["/new/A.app", "/C.app"])
        #expect(result.missing == ["Bee"])
    }

    @Test func rejectsOtherFiles() {
        #expect(throws: LayoutDocument.ImportError.notALayout) { try LayoutDocument.decode(Data("{}".utf8)) }
        #expect(throws: LayoutDocument.ImportError.notALayout) { try LayoutDocument.decode(Data("junk".utf8)) }
        #expect(throws: LayoutDocument.ImportError.newerVersion) {
            try LayoutDocument.decode(Data(#"{"format":"launchstation.layout","version":9}"#.utf8))
        }
    }

    @Test func duplicatesAreRepaired() {
        let folder = LayoutItem.folder(Folder(id: "f", name: "F", apps: ["a", "b", "b"]))
        var layout = Layout(pages: [[.app("a"), .app("a"), folder, .folder(Folder(id: "f", name: "G", apps: ["c"]))]], hidden: ["d", "d"])
        layout.sanitize()
        #expect(text(layout) == ["a[b][c]"])
        #expect(Set(layout.pages[0].map(\.id)).count == 3)
        #expect(layout.hidden == ["d"])
    }

    @Test func neighborsThatVanishTogetherComeBackInOrder() {
        let all = "abcdef".map { AppRecord(id: String($0), name: String($0)) }
        var layout = Layout(pages: [all.map { .app($0.id) }])
        layout.reconcile(installed: all.filter { !["b", "c", "e"].contains($0.id) }, capacity: 12)
        #expect(layout.pages[0].map(\.id) == ["app:a", "app:d", "app:f"])
        layout.reconcile(installed: all, capacity: 12)
        #expect(layout.pages[0].flatMap(\.appIDs).joined() == "abcdef")
    }

    @Test func folderNeighborsThatVanishTogetherComeBackInOrder() {
        let all = "abcdef".map { AppRecord(id: String($0), name: String($0)) }
        var layout = Layout(pages: [[.folder(Folder(id: "f", name: "F", apps: all.map(\.id)))]])
        layout.reconcile(installed: all.filter { !["b", "c"].contains($0.id) }, capacity: 12)
        layout.reconcile(installed: all, capacity: 12)
        #expect(layout.folder("f")?.apps.joined() == "abcdef")
    }

    @Test func damagedPreferencesFallBack() throws {
        let json = #"{"grid":{"columns":900,"rows":-4},"theme":{"style":"sparkly","hue":7},"gesture":"wave"}"#
        let prefs = try JSONDecoder().decode(Preferences.self, from: Data(json.utf8))
        #expect(prefs.grid.columns == 12 && prefs.grid.rows == 3)
        #expect(prefs.theme.style == .automatic && prefs.theme.hue == 1)
        #expect(prefs.gesture == .swipeDown)
        #expect(try JSONDecoder().decode(IconTheme.self, from: Data(#"{"style":"dark"}"#.utf8)).look == .glass, "settings saved before themes existed")
        #expect(try JSONDecoder().decode(IconTheme.self, from: Data(#"{"look":"linen"}"#.utf8)).look == .linen)
        var off = Preferences(); off.hotkey = nil
        #expect(try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(off)) == off)
    }
}

@Suite struct SearchTests {
    let list = ["Safari", "System Settings", "Final Cut Pro", "coconutBattery", "Photos", "Photo Booth", "Adobe Photoshop", "Café", "Xcode", "Music"].map { app($0) }
    private func find(_ q: String) -> [String] { AppSearch.rank(q, in: list).map(\.name) }

    @Test func ranking() {
        #expect(find("photo").prefix(3) == ["Photo Booth", "Photos", "Adobe Photoshop"])
        #expect(find("fcp") == ["Final Cut Pro"])
        #expect(find("battery") == ["coconutBattery"])
        #expect(find("settings sys") == ["System Settings"])
        #expect(find("cafe") == ["Café"])
        #expect(find("phshp") == ["Adobe Photoshop"])
        #expect(find("  ").isEmpty)
        #expect(find("zzz").isEmpty)
        #expect(find("SAF") == ["Safari"])
    }
}

@Suite struct GestureTests {
    /// Moves four fingers in ten steps.
    private func run(dx: Double = 0, dy: Double = 0, scale: Double = 1, fingers: Int = 4, step: Double = 0.02) -> [TrackpadGesture] {
        var recognizer = GestureRecognizer()
        return play(&recognizer, dx, dy, scale, fingers, step, from: 0)
    }
    private func play(_ r: inout GestureRecognizer, _ dx: Double, _ dy: Double, _ scale: Double, _ fingers: Int, _ step: Double, from: Double) -> [TrackpadGesture] {
        (0...10).compactMap { i in
            let t = Double(i) / 10
            let touches = (0..<fingers).map { f -> Touch in
                let ox = (Double(f) - Double(fingers - 1) / 2) * 0.12 * (1 + (scale - 1) * t), oy = (f % 2 == 0 ? 0.05 : -0.05) * (1 + (scale - 1) * t)
                return Touch(id: f, x: 0.5 + ox + dx * t, y: 0.5 + oy + dy * t)
            }
            return r.feed(touches, at: from + Double(i) * step)
        }
    }

    @Test func directions() {
        #expect(run(dy: 0.3) == [.swipeUp])
        #expect(run(dy: -0.3) == [.swipeDown])
        #expect(run(dx: 0.3) == [.swipeRight])
        #expect(run(dx: -0.3) == [.swipeLeft])
        #expect(run(scale: 0.5) == [.pinchIn])
        #expect(run(scale: 1.6) == [.pinchOut])
    }

    @Test func ignoresOtherInput() {
        #expect(run(dy: 0.3, fingers: 3).isEmpty)
        #expect(run(dy: 0.3, fingers: 5).isEmpty)
        #expect(run(dy: 0.05).isEmpty)
        #expect(run(dx: 0.14, dy: 0.2).isEmpty)
        #expect(run(dy: -0.15, step: 0.5).isEmpty, "a slow drift is not a swipe")
    }

    @Test func swipeWithBunchingFingersIsNotAPinch() {
        #expect(run(dx: 0.35, scale: 0.6) == [.swipeRight])
        #expect(run(dx: -0.35, scale: 1.4) == [.swipeLeft])
        #expect(run(dy: -0.45, scale: 0.6) == [.swipeDown])
        #expect(run(dx: 0.03, dy: 0.03, scale: 0.5) == [.pinchIn])
    }

    /// A real pinch: the thumb hardly moves while three fingers come down to it, so the whole hand drifts.
    @Test func pinchWithADriftingHand() {
        for (extra, expected) in [(0, TrackpadGesture.pinchIn), (1, .pinchIn)] {
            var r = GestureRecognizer(), found: [TrackpadGesture] = []
            let fingers = [(0.35, 0.75), (0.48, 0.82), (0.6, 0.78)] + (extra == 1 ? [(0.7, 0.7)] : []), thumb = (0.42, 0.3)
            for i in 0...14 {
                let t = Double(i) / 14
                var touches = fingers.enumerated().map { Touch(id: $0.offset, x: $0.element.0 + (0.45 - $0.element.0) * 0.6 * t, y: $0.element.1 - 0.32 * t) }
                touches.append(Touch(id: 9, x: thumb.0, y: thumb.1 + 0.05 * t))
                if let gesture = r.feed(touches, at: Double(i) * 0.02) { found.append(gesture) }
            }
            #expect(found == [expected], "\(4 + extra) fingers")
        }
    }

    @Test func firesOncePerTouch() {
        var r = GestureRecognizer()
        #expect(play(&r, 0, -0.4, 1, 4, 0.02, from: 0) == [.swipeDown])
        #expect(play(&r, 0, 0.4, 1, 4, 0.02, from: 1).isEmpty, "fingers never lifted")
        _ = r.feed([], at: 2)
        #expect(play(&r, 0, 0.4, 1, 4, 0.02, from: 3) == [.swipeUp])
    }
}

@Suite struct GridTests {
    @Test func slotsMatchCenters() {
        let grid = GridMetrics(frame: CGRect(x: 50, y: 80, width: 700, height: 400), columns: 7, rows: 4)
        for i in 0..<28 { #expect(grid.slot(at: grid.center(i)) == i) }
        #expect(grid.slot(at: CGPoint(x: 0, y: 0)) == nil)
        #expect(grid.slot(at: CGPoint(x: 0, y: 0), clamping: true) == 0)
        #expect(grid.slot(at: CGPoint(x: 9999, y: 9999), clamping: true) == 27)
    }
}
