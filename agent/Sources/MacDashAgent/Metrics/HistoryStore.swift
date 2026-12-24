// The last hour of each metric in 10-second averages, for the phone's detail view.
// Only filled while a panel is connected; a gap in the times is a gap in the graph.

import Foundation

nonisolated enum DetailMetric: String, CaseIterable, Sendable {
    case cpu, memory, gpu, power, network
}

nonisolated struct HistoryStore {
    static let bucket: Int64 = 10_000
    static let length: Int64 = 3_600_000

    private struct Point {
        let time: Int64
        /// CPU %, memory %, GPU %, watts, bytes down, bytes up.
        var values: [Double]
    }

    private var points: [Point] = []
    private var sums: [Double] = []
    private var count = 0
    private var currentBucket: Int64 = -1

    mutating func add(_ stats: StatsMessage) {
        let memory = stats.memory.totalBytes == 0 ? 0
            : Double(stats.memory.usedBytes) / Double(stats.memory.totalBytes) * 100
        add(time: stats.timestamp, values: [stats.cpu.total, memory, stats.gpu?.utilization ?? 0,
                                            stats.power?.systemWatts ?? 0,
                                            Double(stats.network.receivedBytesPerSecond),
                                            Double(stats.network.sentBytesPerSecond)])
    }

    mutating func add(time: Int64, values: [Double]) {
        let bucket = time / Self.bucket
        if bucket != currentBucket {
            flush()
            currentBucket = bucket
            sums = values
            count = 1
        } else {
            for index in sums.indices { sums[index] += values[index] }
            count += 1
        }
        points.removeAll { time - $0.time > Self.length }
    }

    private mutating func flush() {
        guard count > 0 else { return }
        points.append(Point(time: currentBucket * Self.bucket, values: sums.map { $0 / Double(count) }))
        count = 0
    }

    func series(_ metric: DetailMetric) -> (times: [Int64], series: [[Double]]) {
        let columns = switch metric {
        case .cpu: [0]
        case .memory: [1]
        case .gpu: [2]
        case .power: [3]
        case .network: [4, 5]
        }
        let places = metric == .network ? 0 : 1
        return (points.map(\.time), columns.map { column in
            points.map { $0.values[column].rounded(toPlaces: places) }
        })
    }
}
