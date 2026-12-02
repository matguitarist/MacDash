// Per-core CPU usage from Mach tick counters.
// Usage is the delta of busy ticks vs total ticks between two samples,
// so the first sample after launch reports 0%.

import Darwin

nonisolated final class CPUSampler {
    /// Previous tick counters per core: [user, system, idle, nice].
    private var previousTicks: [[UInt32]] = []

    func sample() -> CPUStats {
        var processorCount: natural_t = 0
        var infoArray: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0

        let result = host_processor_info(mach_host_self(),
                                         PROCESSOR_CPU_LOAD_INFO,
                                         &processorCount,
                                         &infoArray,
                                         &infoCount)
        guard result == KERN_SUCCESS, let infoArray else {
            return CPUStats(total: 0, cores: [])
        }
        // The kernel allocated this buffer in our address space; give it back.
        defer {
            let byteCount = vm_size_t(infoCount) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(UInt(bitPattern: infoArray)), byteCount)
        }

        let statesPerCore = Int(CPU_STATE_MAX)
        var currentTicks: [[UInt32]] = []
        currentTicks.reserveCapacity(Int(processorCount))
        for core in 0..<Int(processorCount) {
            let base = core * statesPerCore
            let ticks = (0..<statesPerCore).map { UInt32(bitPattern: infoArray[base + $0]) }
            currentTicks.append(ticks)
        }

        defer { previousTicks = currentTicks }
        guard previousTicks.count == currentTicks.count else {
            return CPUStats(total: 0, cores: Array(repeating: 0, count: currentTicks.count))
        }

        var coreUsages: [Double] = []
        var busySum: UInt64 = 0
        var totalSum: UInt64 = 0

        for (current, previous) in zip(currentTicks, previousTicks) {
            // Wrapping subtraction handles counter overflow.
            let user = UInt64(current[Int(CPU_STATE_USER)] &- previous[Int(CPU_STATE_USER)])
            let system = UInt64(current[Int(CPU_STATE_SYSTEM)] &- previous[Int(CPU_STATE_SYSTEM)])
            let nice = UInt64(current[Int(CPU_STATE_NICE)] &- previous[Int(CPU_STATE_NICE)])
            let idle = UInt64(current[Int(CPU_STATE_IDLE)] &- previous[Int(CPU_STATE_IDLE)])

            let busy = user + system + nice
            let total = busy + idle
            coreUsages.append(total == 0 ? 0 : Double(busy) / Double(total) * 100)
            busySum += busy
            totalSum += total
        }

        let totalUsage = totalSum == 0 ? 0 : Double(busySum) / Double(totalSum) * 100
        return CPUStats(total: totalUsage.rounded(toPlaces: 1),
                        cores: coreUsages.map { $0.rounded(toPlaces: 1) })
    }
}

extension Double {
    nonisolated func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (self * factor).rounded() / factor
    }
}
