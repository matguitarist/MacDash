import Foundation
import Testing
@testable import MacDashAgent

struct TimeMachineTests {
    private let older = Date(timeIntervalSince1970: 1_700_000_000)
    private let newer = Date(timeIntervalSince1970: 1_800_000_000)

    private func prefs(result: Int = 0) -> [String: Any] {
        ["Destinations": [
            ["LastKnownVolumeName": "Old Drive", "RESULT": 0, "SnapshotDates": [older]],
            ["LastKnownVolumeName": "Backup", "RESULT": result,
             "SnapshotDates": [older, newer], "AttemptDates": [newer]],
        ]]
    }

    private func status(_ body: String) -> Data {
        Data("<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>\(body)</dict></plist>".utf8)
    }

    @Test func newestSnapshotWins() throws {
        let backup = try #require(TimeMachineSampler.parsePrefs(prefs()))
        #expect(backup.destination == "Backup")
        #expect(backup.lastBackup == newer.timeIntervalSince1970)
        #expect(!backup.failed)
    }

    @Test func nonZeroResultIsFailed() throws {
        let backup = try #require(TimeMachineSampler.parsePrefs(prefs(result: 18)))
        #expect(backup.failed)
    }

    @Test func missingDestinationsMeansNotSetUp() {
        #expect(TimeMachineSampler.parsePrefs([:]) == nil)
        #expect(TimeMachineSampler.parsePrefs(["Destinations": [[String: Any]]()]) == nil)
        #expect(TimeMachineSampler.stats(prefs: [:], status: nil) == nil)
    }

    @Test func runningWithPercent() throws {
        let parsed = try #require(TimeMachineSampler.parseStatus(
            status("<key>Running</key><true/><key>Percent</key><real>0.42</real><key>BackupPhase</key><string>Copying</string>")))
        #expect(parsed.running)
        #expect(parsed.progress == 0.42)
    }

    @Test func unknownPercentAndHundredScale() throws {
        let unknown = try #require(TimeMachineSampler.parseStatus(
            status("<key>Running</key><true/><key>Percent</key><real>-1</real>")))
        #expect(unknown.running)
        #expect(unknown.progress == nil)
        let hundred = try #require(TimeMachineSampler.parseStatus(
            status("<key>Running</key><true/><key>Percent</key><real>42</real>")))
        #expect(hundred.progress == 0.42)
        let idle = try #require(TimeMachineSampler.parseStatus(status("<key>Running</key><false/>")))
        #expect(!idle.running)
    }

    @Test func snapshotDatesSkipHeaderAndUseLocalTime() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        let dates = TimeMachineSampler.parseSnapshotDates(
            "Snapshot dates for all disks:\n2026-12-12-132628\n2026-12-12-142628\n", timeZone: utc)
        #expect(dates.count == 2)
        #expect(dates[0].timeIntervalSince1970 == 1_797_081_988)
        #expect(TimeMachineSampler.parseSnapshotDates("", timeZone: utc).isEmpty)
        #expect(TimeMachineSampler.parseSnapshotDates("Snapshot dates for all disks:\n", timeZone: utc).isEmpty)
    }

    @Test func fallbackUsesNewestSnapshotAndIsNilWithoutAnything() throws {
        let stats = try #require(TimeMachineSampler.fallbackStats(snapshots: [older, newer], destination: "Backup", status: nil))
        #expect(stats.lastBackup == newer.timeIntervalSince1970)
        #expect(!stats.failed)
        #expect(stats.destination == "Backup")
        #expect(TimeMachineSampler.fallbackStats(snapshots: [], destination: nil, status: nil) == nil)
        #expect(TimeMachineSampler.fallbackStats(snapshots: [], destination: "Backup", status: nil)?.lastBackup == nil)
    }

    @Test func destinationNameFromPlist() {
        let xml = Data("<?xml version=\"1.0\"?><plist version=\"1.0\"><dict><key>Destinations</key><array><dict><key>Name</key><string>TimeMachine</string></dict></array></dict></plist>".utf8)
        #expect(TimeMachineSampler.parseDestinationName(xml) == "TimeMachine")
        #expect(TimeMachineSampler.parseDestinationName(Data()) == nil)
    }

    @Test func combinedStatsEncodeWithoutNulls() throws {
        let stats = try #require(TimeMachineSampler.stats(
            prefs: prefs(), status: status("<key>Running</key><true/><key>Percent</key><real>0.5</real>")))
        #expect(stats.running)
        #expect(stats.progress == 0.5)
        let data = try #require(MessageCoder.encode(stats))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["destination"] as? String == "Backup")
    }
}
