// Memory usage matching Activity Monitor's "Memory Used":
// app memory (internal - purgeable) + wired + compressed.

import Darwin
import Foundation

nonisolated final class MemorySampler {
    private let totalBytes = ProcessInfo.processInfo.physicalMemory
    private let pageSize = UInt64(getpagesize())

    func sample() -> MemoryStats {
        var stats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let result = withUnsafeMutablePointer(to: &stats) { statsPointer in
            statsPointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else {
            return MemoryStats(usedBytes: 0, totalBytes: totalBytes, compressedBytes: 0, swapUsedBytes: 0)
        }

        let appPages = UInt64(stats.internal_page_count) - min(UInt64(stats.internal_page_count),
                                                                UInt64(stats.purgeable_count))
        let wiredPages = UInt64(stats.wire_count)
        let compressedPages = UInt64(stats.compressor_page_count)

        let usedBytes = (appPages + wiredPages + compressedPages) * pageSize
        return MemoryStats(usedBytes: min(usedBytes, totalBytes),
                           totalBytes: totalBytes,
                           compressedBytes: compressedPages * pageSize,
                           swapUsedBytes: swapUsedBytes())
    }

    /// Reads `vm.swapusage` via sysctl.
    private func swapUsedBytes() -> UInt64 {
        var usage = xsw_usage()
        var size = MemoryLayout<xsw_usage>.size
        guard sysctlbyname("vm.swapusage", &usage, &size, nil, 0) == 0 else { return 0 }
        return usage.xsu_used
    }
}
