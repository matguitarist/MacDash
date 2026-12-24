import Foundation
import Testing
@testable import MacDashAgent

/// Agent 0.5.0: Today page, Controls page, jumping to a Claude session.
struct PagesTests {
    @Test func slipwayListsDecodeAndKeepWhatThePhoneShows() throws {
        let json = #"{"nextOffset":1,"tasks":[{"created":"2026-12-01","hasNotes":true,"heading":"General","id":"685ef831","#
            + #""modified":"2026-12-01","project":"MacDash","status":"open","tags":["needs-owner"],"#
            + #""title":"Pick a real name"},{"id":"a1","title":"Inbox idea"}],"total":8}"#
        let list = try #require(SlipwayCLI.decodeList(Data(json.utf8)))
        #expect(list.total == 8)
        #expect(list.tasks.map(\.id) == ["685ef831", "a1"])
        #expect(list.tasks[0].project == "MacDash")
        #expect(list.tasks[0].heading == "General")
        #expect(list.tasks[1].project == nil)
        #expect(SlipwayCLI.decodeList(Data("Slipway is locked".utf8)) == nil)
    }

    /// Slipway answers its errors as JSON; the phone shows the sentence, not the JSON.
    @Test func slipwayErrorsKeepOnlyTheirSentence() {
        let json = #"{"error":{"code":"usage","message":"tasks list has no option --today."},"ok":false}"#
        #expect(Tool.message(stdout: Data(json.utf8), fallback: json) == "tasks list has no option --today.")
        #expect(Tool.message(stdout: Data(), fallback: " no such file \n") == "no such file")
        #expect(Tool.message(stdout: Data(), fallback: "") == nil)
    }

    @Test func aToolThatHangsIsStopped() async {
        let result = await Tool.run("/bin/sleep", ["5"], timeout: .milliseconds(200), name: "Slipway")
        #expect(result == .failure(Tool.Failure(message: "Slipway didn't answer")))
    }

    @Test func emptySlipwayListCountsZero() throws {
        let list = try #require(SlipwayCLI.decodeList(Data(#"{"tasks":[],"total":0}"#.utf8)))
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
