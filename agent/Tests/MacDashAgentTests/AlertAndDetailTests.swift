import Foundation
import Testing
@testable import MacDashAgent

struct AlertAndDetailTests {
    private let start = Date(timeIntervalSince1970: 1_796_000_000)

    private func disk(_ name: String, free: Double, readOnly: Bool = false) -> DiskStats {
        DiskStats(name: name, usedBytes: UInt64((100 - free) * 1e9), totalBytes: 100_000_000_000, isReadOnly: readOnly)
    }

    private func backup(failed: Bool, running: Bool = false) -> TimeMachineStats {
        TimeMachineStats(lastBackup: 1, running: running, progress: nil, failed: failed, destination: "Backup")
    }

    @Test func aLowDiskAlertsUntilItReallyHasRoom() {
        var rules = AlertRules()
        func ids(_ free: Double) -> [String] {
            rules.evaluate(now: start, thermal: nil, disks: [disk("SSD", free: free)], swapUsed: 0, timeMachine: nil).map(\.id)
        }
        #expect(ids(11) == [])
        #expect(ids(9) == ["disk:SSD"])
        #expect(ids(11) == ["disk:SSD"]) // hovering at the limit is still the same alert
        #expect(ids(12) == [])
        #expect(ids(11) == [])
    }

    /// An NTFS disk mounted read-only is 100% full for good, and a backup disk fills up by design.
    @Test func disksNobodyCanCleanDoNotAlert() {
        var rules = AlertRules()
        let alerts = rules.evaluate(now: start, thermal: nil,
                                    disks: [disk("NTFS", free: 0, readOnly: true), disk("Backup", free: 1)],
                                    swapUsed: 0, timeMachine: backup(failed: false))
        #expect(alerts.isEmpty)
    }

    @Test func heatStaysForAMinuteAfterItCools() {
        var rules = AlertRules()
        func ids(_ state: String, at seconds: TimeInterval) -> [String] {
            rules.evaluate(now: start + seconds, thermal: ThermalStats(socCelsius: 95, ssdCelsius: nil, state: state),
                           disks: [], swapUsed: 0, timeMachine: nil).map(\.id)
        }
        #expect(ids("fair", at: 0) == [])
        #expect(ids("serious", at: 1) == ["heat"])
        #expect(ids("fair", at: 30) == ["heat"])
        #expect(ids("nominal", at: 62) == [])
    }

    @Test func swapAlertsOnAJumpNotOnItsSize() {
        var rules = AlertRules()
        func alerts(_ used: UInt64, at seconds: TimeInterval) -> [MacAlert] {
            rules.evaluate(now: start + seconds, thermal: nil, disks: [], swapUsed: used, timeMachine: nil)
        }
        #expect(alerts(8_000_000_000, at: 0).isEmpty)
        #expect(alerts(9_000_000_000, at: 60).isEmpty)
        #expect(alerts(10_500_000_000, at: 120).first?.value == 2_500_000_000)
        #expect(alerts(10_500_000_000, at: 721).isEmpty) // no longer growing
    }

    @Test func aFailedBackupAlertsUnlessOneIsRunning() {
        var rules = AlertRules()
        #expect(rules.evaluate(now: start, thermal: nil, disks: [], swapUsed: 0, timeMachine: backup(failed: true)).map(\.id) == ["backup"])
        #expect(rules.evaluate(now: start, thermal: nil, disks: [], swapUsed: 0, timeMachine: backup(failed: true, running: true)).isEmpty)
    }

    @Test func readOnlyIsNotSentToThePhone() throws {
        let data = try #require(MessageCoder.encode(disk("A", free: 50, readOnly: true)))
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["name", "usedBytes", "totalBytes"])
    }

    @Test func historyAveragesTenSecondsAndKeepsAnHour() {
        var history = HistoryStore()
        for second in 0..<20 { history.add(time: Int64(second) * 1000, values: [Double(second), 0, 0, 0, 100, 200]) }
        history.add(time: 20_000, values: [50, 0, 0, 0, 0, 0])
        #expect(history.series(.cpu).times == [0, 10_000])
        #expect(history.series(.cpu).series == [[4.5, 14.5]])
        #expect(history.series(.network).series == [[100, 100], [200, 200]])
        history.add(time: 3_605_000, values: [1, 0, 0, 0, 0, 0])
        #expect(history.series(.cpu).times == [10_000, 20_000])
    }

    @Test func topReadsTheLastTable() {
        let output = """
        Processes: 700 total
        PID   %CPU COMMAND
        1     0.0  launchd
        PID   %CPU COMMAND
        3180  90.3 JumpConnect
        4000  12.5 Google Chrome He
        """
        #expect(TopProcesses.parse(output) == [
            .init(pid: 3180, value: 90.3, command: "JumpConnect"),
            .init(pid: 4000, value: 12.5, command: "Google Chrome He"),
        ])
        #expect(TopProcesses.number("1073M") == 1_125_122_048.0)
        #expect(TopProcesses.number("2G+") == 2_147_483_648.0)
        #expect(TopProcesses.number("N/A") == nil)
    }

    @Test func macOSItselfCannotBeQuit() {
        #expect(!TopProcesses.canQuit(pid: 1, path: "/sbin/launchd", app: nil))
        #expect(!TopProcesses.canQuit(pid: getpid(), path: "/tmp/x", app: nil))
        #expect(!TopProcesses.quit(pid: getppid(), path: "/not/that/program").ok)
    }

    /// The real Mac answers with real processes, heaviest first.
    @Test func readingThisMacsProcessesWorks() async throws {
        let memory = try #require(await TopProcesses.read(.memory))
        #expect(!memory.isEmpty && memory.count <= 5)
        #expect(memory.map(\.value) == memory.map(\.value).sorted(by: >))
        #expect(await TopProcesses.read(.gpu) == nil)
    }
}
