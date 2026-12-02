// Power draw in watts.
// - System: the SMC's PSTR key, the whole Mac's DC input.
// - GPU: the "GPU Energy" counter in IOReport's "Energy Model" group, as a
//   delta between two samples. (On M4 the CPU counters in that group read 0,
//   so CPU power is not reported.)
// Either is nil where the Mac doesn't provide it (Intel Macs, VMs).

import Foundation

nonisolated final class PowerSampler {
    private typealias CopyChannelsInGroup = @convention(c)
        (CFString?, CFString?, UInt64, UInt64, UInt64) -> Unmanaged<CFMutableDictionary>?
    private typealias CreateSubscription = @convention(c)
        (UnsafeRawPointer?, CFMutableDictionary, UnsafeMutablePointer<Unmanaged<CFMutableDictionary>?>,
         UInt64, CFTypeRef?) -> Unmanaged<CFTypeRef>?
    private typealias CreateSamples = @convention(c)
        (CFTypeRef, CFMutableDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias CreateSamplesDelta = @convention(c)
        (CFDictionary, CFDictionary, CFTypeRef?) -> Unmanaged<CFDictionary>?
    private typealias SimpleGetIntegerValue = @convention(c) (CFDictionary, Int32) -> Int64
    private typealias ChannelGetString = @convention(c) (CFDictionary) -> Unmanaged<CFString>?

    private let smc = SMC()

    private let createSamples: CreateSamples?
    private let createSamplesDelta: CreateSamplesDelta?
    private let simpleGetIntegerValue: SimpleGetIntegerValue?
    private let channelName: ChannelGetString?
    private let unitLabel: ChannelGetString?
    private var subscription: CFTypeRef?
    private var subscribedChannels: CFMutableDictionary?

    private var previousSample: CFDictionary?
    private var previousSampleTime: Date?

    init() {
        createSamples = PrivateSymbols.ioReportFunction("IOReportCreateSamples", as: CreateSamples.self)
        createSamplesDelta = PrivateSymbols.ioReportFunction("IOReportCreateSamplesDelta",
                                                              as: CreateSamplesDelta.self)
        simpleGetIntegerValue = PrivateSymbols.ioReportFunction("IOReportSimpleGetIntegerValue",
                                                                 as: SimpleGetIntegerValue.self)
        channelName = PrivateSymbols.ioReportFunction("IOReportChannelGetChannelName", as: ChannelGetString.self)
        unitLabel = PrivateSymbols.ioReportFunction("IOReportChannelGetUnitLabel", as: ChannelGetString.self)

        guard let copyChannels = PrivateSymbols.ioReportFunction("IOReportCopyChannelsInGroup",
                                                                 as: CopyChannelsInGroup.self),
              let createSubscription = PrivateSymbols.ioReportFunction("IOReportCreateSubscription",
                                                                       as: CreateSubscription.self),
              let channels = copyChannels("Energy Model" as CFString, nil, 0, 0, 0)?.takeRetainedValue()
        else { return }

        var subscribed: Unmanaged<CFMutableDictionary>?
        subscription = createSubscription(nil, channels, &subscribed, 0, nil)?.takeRetainedValue()
        subscribedChannels = subscribed?.takeRetainedValue()
    }

    func sample() -> PowerStats? {
        let system = smc?.readFloat("PSTR").flatMap { $0 >= 0 ? Double($0) : nil }
        let gpu = sampleGPUWatts()
        guard system != nil || gpu != nil else { return nil }
        return PowerStats(systemWatts: system.map(Self.round), gpuWatts: gpu.map(Self.round))
    }

    private func sampleGPUWatts() -> Double? {
        guard let subscription, let subscribedChannels, let createSamples,
              let current = createSamples(subscription, subscribedChannels, nil)?.takeRetainedValue()
        else { return nil }
        let now = Date()
        defer {
            previousSample = current
            previousSampleTime = now
        }
        guard let previousSample, let previousSampleTime, let createSamplesDelta,
              let delta = createSamplesDelta(previousSample, current, nil)?.takeRetainedValue(),
              let channels = (delta as NSDictionary)["IOReportChannels"] as? [CFDictionary]
        else { return nil }

        let elapsed = now.timeIntervalSince(previousSampleTime)
        guard elapsed > 0.1 else { return nil }

        for channel in channels where channelName?(channel)?.takeUnretainedValue() as String? == "GPU Energy" {
            guard let simpleGetIntegerValue,
                  let joulesPerUnit = Self.joules(perUnit: unitLabel?(channel)?.takeUnretainedValue() as String?)
            else { return nil }
            let energy = Double(simpleGetIntegerValue(channel, 0)) * joulesPerUnit
            return max(energy / elapsed, 0)
        }
        return nil
    }

    private static func joules(perUnit label: String?) -> Double? {
        switch label {
        case "mJ": 1e-3
        case "uJ", "µJ": 1e-6
        case "nJ": 1e-9
        default: nil
        }
    }

    private static func round(_ watts: Double) -> Double {
        (watts * 100).rounded() / 100
    }
}
