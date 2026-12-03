import Foundation
import Testing
@testable import MacDashAgent

/// Agent 0.5.0: Today page, Controls page, jumping to a Claude session.
struct PagesTests {
    @Test func thimbleListsDecodeAndKeepWhatThePhoneShows() throws {
        let json = #"{"nextOffset":1,"tasks":[{"created":"2026-12-01","hasNotes":true,"heading":"General","id":"685ef831","#
            + #""modified":"2026-12-01","project":"MacDash Roadmap","status":"open","tags":["needs-owner"],"#
            + #""title":"Pick a real name"},{"id":"a1","title":"Inbox idea"}],"total":8}"#
        let list = try #require(ThimbleCLI.decodeList(Data(json.utf8)))
        #expect(list.total == 8)
        #expect(list.tasks.map(\.id) == ["685ef831", "a1"])
        #expect(list.tasks[0].project == "MacDash Roadmap")
        #expect(list.tasks[0].heading == "General")
        #expect(list.tasks[1].project == nil)
        #expect(ThimbleCLI.decodeList(Data("Thimble is locked".utf8)) == nil)
    }

    @Test func emptyThimbleListCountsZero() throws {
        let list = try #require(ThimbleCLI.decodeList(Data(#"{"tasks":[],"total":0}"#.utf8)))
        #expect(list.tasks.isEmpty)
        #expect(list.total == 0)
    }

    @Test func sessionTabIsFoundByItsTitle() {
        #expect(SessionFocus.matches("◐ New page ideas", session: "New page ideas"))
        #expect(SessionFocus.matches("✳ new PAGE ideas", session: "New page ideas"))
        #expect(!SessionFocus.matches("✳ Metroid Fusion for LauncherPlus", session: "New page ideas"))
        #expect(!SessionFocus.matches(nil, session: "New page ideas"))
        // Every untitled session would match the first tab.
        #expect(!SessionFocus.matches("Untitled session", session: "Untitled session"))
        #expect(!SessionFocus.matches("zsh", session: " "))
    }

    @Test func controlMessagesDecode() throws {
        let volume = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"control","name":"volume","level":0.42}"#.utf8)))
        #expect(volume.name == "volume")
        #expect(volume.level == 0.42)
        let mic = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"control","name":"microphone","on":true}"#.utf8)))
        #expect(mic.on == true)
        let output = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"control","name":"output","device":"BuiltInSpeakerDevice"}"#.utf8)))
        #expect(output.device == "BuiltInSpeakerDevice")
        let task = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"completeTask","id":"685ef831"}"#.utf8)))
        #expect(task.id == "685ef831")
    }

    @Test func controlsLeaveOutWhatTheDeviceLacks() throws {
        let controls = ControlsStats(outputs: [AudioDeviceInfo(id: "hdmi", name: "LG")], output: "hdmi",
                                     volume: nil, muted: nil, microphone: nil, microphoneMuted: nil, keepAwake: false)
        let data = try #require(MessageCoder.encode(controls))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        for key in ["volume", "muted", "microphone", "microphoneMuted"] {
            #expect(object[key] == nil, "\(key) should be omitted")
        }
        #expect(object["keepAwake"] as? Bool == false)
    }

    /// The real Mac: whatever it has, reading the controls and presence must not crash or hang.
    @Test func readingThisMacWorks() {
        let state = MacControls().state()
        if let output = state.output { #expect(state.outputs.contains { $0.id == output }) }
        if let volume = state.volume { #expect((0...1).contains(volume)) }
        #expect(PresenceSampler.sample().idleSeconds >= 0)
    }
}
