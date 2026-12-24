// When something on the Mac deserves a look: the chip under heat pressure, a disk
// almost full, swap growing fast, a failed backup. Each starts at one level and ends
// at another, so a value hovering at the limit doesn't chime again and again.

import Foundation

nonisolated struct AlertRules {
    static let lowDiskPercent = 10.0
    static let diskRecoveredPercent = 12.0
    static let swapGrowth: UInt64 = 2_000_000_000
    static let swapWindow: TimeInterval = 600
    static let coolDown: TimeInterval = 60

    private var lastHot: Date?
    private var lowDisks: Set<String> = []
    private var swap: [(time: Date, used: UInt64)] = []

    mutating func evaluate(now: Date, thermal: ThermalStats?, disks: [DiskStats], swapUsed: UInt64,
                           timeMachine: TimeMachineStats?) -> [MacAlert] {
        var alerts: [MacAlert] = []

        if let thermal, ["serious", "critical"].contains(thermal.state) { lastHot = now }
        if let hot = lastHot, now.timeIntervalSince(hot) < Self.coolDown {
            alerts.append(MacAlert(id: "heat", kind: .heat, name: nil, value: thermal?.socCelsius))
        }

        var stillLow: Set<String> = []
        // A backup disk fills up by design, and a read-only one can't be cleaned from here.
        for disk in disks where !disk.isReadOnly && disk.totalBytes > 0 && disk.name != timeMachine?.destination {
            let free = Double(disk.totalBytes - min(disk.usedBytes, disk.totalBytes)) / Double(disk.totalBytes) * 100
            let limit = lowDisks.contains(disk.name) ? Self.diskRecoveredPercent : Self.lowDiskPercent
            guard free < limit else { continue }
            stillLow.insert(disk.name)
            alerts.append(MacAlert(id: "disk:\(disk.name)", kind: .disk, name: disk.name, value: free.rounded(.down)))
        }
        lowDisks = stillLow

        swap.removeAll { now.timeIntervalSince($0.time) > Self.swapWindow }
        // One point every 10 s is plenty for a 10-minute window.
        if swap.last.map({ now.timeIntervalSince($0.time) >= 10 }) ?? true { swap.append((now, swapUsed)) }
        if let lowest = swap.map(\.used).min(), swapUsed > lowest, swapUsed - lowest >= Self.swapGrowth {
            alerts.append(MacAlert(id: "swap", kind: .swap, name: nil, value: Double(swapUsed - lowest)))
        }

        if let timeMachine, timeMachine.failed, !timeMachine.running {
            alerts.append(MacAlert(id: "backup", kind: .backup, name: timeMachine.destination, value: nil))
        }
        return alerts
    }
}
