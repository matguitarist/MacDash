// GPU utilization from the IORegistry. On Apple silicon the AGXAccelerator
// (an IOAccelerator subclass) publishes a "PerformanceStatistics" dictionary
// that includes "Device Utilization %". No private frameworks needed.

import Foundation
import IOKit

nonisolated final class GPUSampler {
    func sample() -> GPUStats? {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault,
                                           IOServiceMatching("IOAccelerator"),
                                           &iterator) == KERN_SUCCESS else { return nil }
        defer { IOObjectRelease(iterator) }

        var highestUtilization: Int?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            defer {
                IOObjectRelease(entry)
                entry = IOIteratorNext(iterator)
            }
            // Read only this property instead of the whole (large) property table.
            guard let property = IORegistryEntryCreateCFProperty(entry,
                                                                 "PerformanceStatistics" as CFString,
                                                                 kCFAllocatorDefault, 0)?
                    .takeRetainedValue(),
                  let statistics = property as? [String: Any],
                  let utilization = statistics["Device Utilization %"] as? Int
            else { continue }
            highestUtilization = max(highestUtilization ?? 0, utilization)
        }

        return highestUtilization.map { GPUStats(utilization: Double(min(max($0, 0), 100))) }
    }
}
