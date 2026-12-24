import Foundation
import Testing
@testable import MacDashAgent

struct MessageTests {
    private func json(_ message: some Encodable) throws -> [String: Any] {
        let data = try #require(MessageCoder.encode(message))
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func stats(thermal: ThermalStats? = nil, power: PowerStats? = nil) -> StatsMessage {
        StatsMessage(timestamp: 1,
                     cpu: CPUStats(total: 1, cores: [1]),
                     memory: MemoryStats(usedBytes: 1, totalBytes: 2, compressedBytes: 0, swapUsedBytes: 0),
                     gpu: nil,
                     network: NetworkStats(receivedBytesPerSecond: 0, sentBytesPerSecond: 0, localAddress: nil),
                     disks: [],
                     thermal: thermal,
                     power: power,
                     nowPlaying: nil,
                     claude: nil,
                     gemini: nil,
                     tasks: nil,
                     presence: nil,
                     controls: nil,
                     timeMachine: nil,
                     alerts: [])
    }

    /// Older panels and Intel Macs rely on missing fields being left out, not null.
    @Test func missingReadingsAreLeftOut() throws {
        let object = try json(stats())
        #expect(object["type"] as? String == "stats")
        for key in ["gpu", "thermal", "power", "nowPlaying", "claude", "gemini"] {
            #expect(object[key] == nil, "\(key) should be omitted")
        }
    }

    @Test func powerKeepsOnlyWhatTheMacReports() throws {
        let object = try json(stats(power: PowerStats(systemWatts: 31.2, gpuWatts: nil)))
        let power = try #require(object["power"] as? [String: Any])
        #expect(power["systemWatts"] as? Double == 31.2)
        #expect(power["gpuWatts"] == nil)
    }

    @Test func incomingMessagesDecode() throws {
        let auth = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"auth","token":"K7QX4M"}"#.utf8)))
        #expect(auth.type == "auth")
        #expect(auth.token == "K7QX4M")
        let run = try #require(MessageCoder.decodeIncoming(Data(#"{"type":"runAction","id":"terminal"}"#.utf8)))
        #expect(run.id == "terminal")
        #expect(MessageCoder.decodeIncoming(Data("not json".utf8)) == nil)
    }

    @Test func actionsFileReadsTheTerminalKind() throws {
        let file = #"[{"id":"terminal","title":"Terminal","icon":"terminal","kind":"terminal","value":""},"#
            + #"{"id":"shot","title":"Screenshot","icon":"screenshot","kind":"keys","value":"f13"}]"#
        let actions = try JSONDecoder().decode([DashAction].self, from: Data(file.utf8))
        #expect(actions.map(\.kind) == [.terminal, .keys])
        #expect(ActionStore.defaultActions.first { $0.id == "screenshot" }?.value == "f13")
    }

    @Test func f13IsAFunctionKey() {
        #expect(KeyCodes.map["f13"] == 105)
        #expect(KeyCodes.map["printscreen"] == 105)
        #expect(KeyCodes.functionKeys.contains(105))
        #expect(!KeyCodes.functionKeys.contains(KeyCodes.map["a"]!))
    }
}
