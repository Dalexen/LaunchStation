import Foundation
import Testing
@testable import LaunchStation

/// Switching macOS's gestures off and back on, with pretend switches.
@MainActor @Suite struct GestureSwitchTests {
    private final class Fake { var values: [SystemGesture: Bool] = [.missionControl: true, .appExpose: false, .desktop: true] }
    private let fake = Fake()
    private let journal = UserDefaults(suiteName: "LaunchStationTests-" + UUID().uuidString)!

    private func make() -> GestureSwitches {
        GestureSwitches(backend: .init(read: { [fake] in fake.values[$0] }, write: { [fake] in fake.values[$0] = $1 }), journal: journal)
    }

    @Test func siriIsOffOnlyWhilePinching() {
        let switches = make()
        switches.use(.swipeDown)
        #expect(fake.values[.siri] == nil)
        switches.use(.pinchIn)
        #expect(fake.values[.siri] == false)
        switches.use(.pinchOut)
        #expect(fake.values[.siri] == false, "pinching in closes the launcher then")
        switches.use(nil)
        #expect(fake.values[.siri] == nil, "back to never having been touched")
    }

    @Test func missionControlComesBackAfterClosing() async {
        let switches = make()
        switches.isLauncherOpen = true
        #expect(fake.values == [.missionControl: false, .appExpose: false, .desktop: false])
        switches.isLauncherOpen = false
        #expect(fake.values[.missionControl] == false, "the closing swipe is still under way")
        switches.isLauncherOpen = true
        try? await Task.sleep(for: .seconds(0.9))
        #expect(fake.values[.missionControl] == false, "it was opened again")
        switches.isLauncherOpen = false
        for _ in 0..<60 where fake.values[.missionControl] == false { try? await Task.sleep(for: .seconds(0.05)) }
        #expect(fake.values == [.missionControl: true, .appExpose: false, .desktop: true], "App Exposé was off to begin with")
    }

    @Test func quittingRestoresAndSoDoesTheNextStartAfterACrash() {
        let first = make()
        first.use(.pinchIn)
        first.isLauncherOpen = true
        first.restore()
        #expect(fake.values == [.missionControl: true, .appExpose: false, .desktop: true])

        first.use(.pinchIn)
        first.isLauncherOpen = false
        first.isLauncherOpen = true
        // The app is cut off here, and starts again.
        let second = make()
        second.use(.pinchIn)
        #expect(fake.values == [.siri: false, .missionControl: true, .appExpose: false, .desktop: true])
        second.restore()
        #expect(fake.values[.siri] == nil)
    }
}
