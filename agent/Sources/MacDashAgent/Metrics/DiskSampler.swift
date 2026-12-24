// Capacity of mounted local volumes (boot volume, /Volumes/UserData, externals).
// Disk usage changes slowly, so the collector only calls this every few seconds.

import Foundation

nonisolated final class DiskSampler {
    private let resourceKeys: [URLResourceKey] = [
        .volumeNameKey,
        .volumeTotalCapacityKey,
        .volumeAvailableCapacityForImportantUsageKey,
        .volumeAvailableCapacityKey,
        .volumeIsLocalKey,
        .volumeIsBrowsableKey,
        .volumeIsReadOnlyKey,
    ]

    func sample() -> [DiskStats] {
        let volumeURLs = FileManager.default.mountedVolumeURLs(
            includingResourceValuesForKeys: resourceKeys,
            options: [.skipHiddenVolumes]) ?? []

        return volumeURLs.compactMap { url -> DiskStats? in
            guard let values = try? url.resourceValues(forKeys: Set(resourceKeys)),
                  values.volumeIsLocal == true,
                  values.volumeIsBrowsable == true,
                  let total = values.volumeTotalCapacity, total > 0
            else { return nil }

            // "Important usage" counts purgeable space as free, like Finder does,
            // but it is 0 on volumes that aren't APFS system disks (NTFS, Time
            // Machine). Take whichever number is larger.
            let important = values.volumeAvailableCapacityForImportantUsage ?? 0
            let plain = Int64(values.volumeAvailableCapacity ?? 0)
            let available = max(important, plain)
            let totalBytes = UInt64(total)
            let usedBytes = totalBytes - min(totalBytes, UInt64(max(available, 0)))
            return DiskStats(name: values.volumeName ?? url.lastPathComponent,
                             usedBytes: usedBytes,
                             totalBytes: totalBytes,
                             // The system volume is sealed, yet its free space is the data volume's.
                             isReadOnly: values.volumeIsReadOnly == true && url.path != "/")
        }
    }
}
