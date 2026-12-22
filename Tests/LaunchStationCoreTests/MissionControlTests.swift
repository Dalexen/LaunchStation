import CoreGraphics
import LaunchStationCore
import Testing

@Suite struct MissionControlTests {
    private let screens = [CGSize(width: 1680, height: 1050)]
    private func window(_ owner: String, _ level: Int, _ width: Double, _ height: Double) -> [String: Any] {
        [kCGWindowOwnerName as String: owner, kCGWindowLayer as String: level, kCGWindowBounds as String: ["X": 0.0, "Y": 0.0, "Width": width, "Height": height]]
    }

    @Test func ordinaryDesktopIsNotMissionControl() {
        #expect(!MissionControl.isOpen(windows: [window("Dock", 20, 1680, 1050), window("Safari", 0, 1680, 1050), window("WindowManager", -2147483624, 1680, 1050), window("Dock", 18, 200, 100)], screens: screens))
    }
    @Test func extraDockWindowIs() {
        #expect(MissionControl.isOpen(windows: [window("Dock", 20, 1680, 1050), window("Dock", 18, 1680, 1050)], screens: screens))
        // As seen on macOS 27.
        #expect(MissionControl.isOpen(windows: [window("WindowManager", -2147483624, 1680, 1050), window("WindowManager", 14, 1680, 96)], screens: screens))
    }

    private func dropped(_ phases: [Int64], by filter: inout SwipeFilter) -> [Bool] {
        var result: [Bool] = []
        for phase in phases { result.append(filter.feed(phase: phase)) }
        return result
    }

    @Test func swipesAreBlockedOnlyWhileOpen() {
        var filter = SwipeFilter()
        #expect(dropped([1, 2, 4], by: &filter) == [false, false, false])
        filter.isBlocking = true
        #expect(dropped([1, 2, 4], by: &filter) == [true, true, true])
    }

    @Test func aSwipeIsNeverCutInHalf() {
        var filter = SwipeFilter()
        filter.isBlocking = true
        #expect(dropped([1], by: &filter) == [true])
        filter.isBlocking = false // the swipe itself closed the launcher
        #expect(dropped([2, 4, 1], by: &filter) == [true, true, false])
        filter.isBlocking = true // and this one opened it
        #expect(dropped([2, 8, 1], by: &filter) == [false, false, true])
    }
}
