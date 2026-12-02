import CoreGraphics
import Testing
@testable import MacDashAgent

/// The flags a synthetic key carries must match a real keyboard's, or macOS
/// shortcuts defined with them don't fire.
struct KeyEventTests {
    @Test func missionControlKeysCarryTheArrowFlags() throws {
        // macOS stores Mission Control as Control + Up with the Fn flag: a real
        // arrow key always has Fn and Numeric Pad set.
        let event = try #require(KeyCodes.event(for: "ctrl+up"))
        #expect(event.keyCode == 126)
        #expect(event.flags.contains(.maskControl))
        #expect(event.flags.contains(.maskSecondaryFn))
        #expect(event.flags.contains(.maskNumericPad))
    }

    @Test func functionKeysCarryFn() throws {
        let event = try #require(KeyCodes.event(for: "f13"))
        #expect(event.flags == .maskSecondaryFn)
    }

    @Test func letterKeysCarryOnlyTheirModifiers() throws {
        let event = try #require(KeyCodes.event(for: "ctrl+cmd+q"))
        #expect(event.flags == [.maskControl, .maskCommand])
    }

    @Test func unknownKeysAreRefused() {
        #expect(KeyCodes.event(for: "cmd+banana") == nil)
    }
}
