// Network throughput from per-interface byte counters (getifaddrs / AF_LINK).
// macOS exposes these as 32-bit counters, so deltas use wrapping subtraction
// per interface. Only physical interfaces ("en*") are counted, which skips
// loopback, VPN tunnels (utun) and bridges to avoid double counting.

import Darwin
import Foundation

nonisolated final class NetworkSampler {
    private struct Counters {
        let received: UInt32
        let sent: UInt32
    }

    private var previousCounters: [String: Counters] = [:]
    private var previousSampleTime: Date?

    func sample() -> NetworkStats {
        let now = Date()
        var currentCounters: [String: Counters] = [:]
        var primaryAddress: String?

        var interfaceList: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&interfaceList) == 0, let firstInterface = interfaceList else {
            return NetworkStats(receivedBytesPerSecond: 0, sentBytesPerSecond: 0, localAddress: nil)
        }
        defer { freeifaddrs(interfaceList) }

        for interfacePointer in sequence(first: firstInterface, next: { $0.pointee.ifa_next }) {
            let interface = interfacePointer.pointee
            let name = String(cString: interface.ifa_name)
            guard name.hasPrefix("en"), let address = interface.ifa_addr else { continue }

            switch Int32(address.pointee.sa_family) {
            case AF_LINK:
                // Link-level entry carries the byte counters.
                guard let data = interface.ifa_data else { continue }
                let linkData = data.assumingMemoryBound(to: if_data.self).pointee
                currentCounters[name] = Counters(received: linkData.ifi_ibytes, sent: linkData.ifi_obytes)

            case AF_INET:
                // First IPv4 address on an "en" interface (en0 is listed first on most Macs).
                if primaryAddress == nil {
                    primaryAddress = Self.ipv4String(from: address)
                }

            default:
                continue
            }
        }

        defer {
            previousCounters = currentCounters
            previousSampleTime = now
        }

        guard let previousSampleTime else {
            return NetworkStats(receivedBytesPerSecond: 0, sentBytesPerSecond: 0, localAddress: primaryAddress)
        }

        var receivedDelta: UInt64 = 0
        var sentDelta: UInt64 = 0
        for (name, current) in currentCounters {
            guard let previous = previousCounters[name] else { continue }
            receivedDelta += UInt64(current.received &- previous.received)
            sentDelta += UInt64(current.sent &- previous.sent)
        }

        let elapsed = max(now.timeIntervalSince(previousSampleTime), 0.001)
        return NetworkStats(receivedBytesPerSecond: UInt64(Double(receivedDelta) / elapsed),
                            sentBytesPerSecond: UInt64(Double(sentDelta) / elapsed),
                            localAddress: primaryAddress)
    }

    private static func ipv4String(from address: UnsafeMutablePointer<sockaddr>) -> String? {
        var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
        let result = getnameinfo(address, socklen_t(address.pointee.sa_len),
                                 &hostBuffer, socklen_t(hostBuffer.count),
                                 nil, 0, NI_NUMERICHOST)
        guard result == 0 else { return nil }
        let bytes = hostBuffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        return String(decoding: bytes, as: UTF8.self)
    }
}
