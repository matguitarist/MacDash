// Temperatures on Apple silicon from the HID event system, the same sensors
// powermetrics and Stats read. On an M4 Mac mini they are named:
//   "PMU tdie1"…"PMU tdie14", "PMU2 tdie1"…  on-die sensors across the chip
//   "PMU tdev*", "PMU tcal"                  around the chip
//   "NAND CH0 temp"                          the SSD
// The names don't say which die sensor sits on the CPU or the GPU, so the
// agent reports the hottest die sensor as the chip ("SoC") temperature.
// Intel Macs have none of these: the sampler then returns nil.

import Foundation

nonisolated final class TemperatureSampler {
    private typealias ClientCreate = @convention(c) (CFAllocator?) -> Unmanaged<CFTypeRef>?
    private typealias ClientSetMatching = @convention(c) (CFTypeRef, CFDictionary) -> Int32
    private typealias ClientCopyServices = @convention(c) (CFTypeRef) -> Unmanaged<CFArray>?
    private typealias ServiceCopyProperty = @convention(c) (CFTypeRef, CFString) -> Unmanaged<CFTypeRef>?
    private typealias ServiceCopyEvent = @convention(c) (CFTypeRef, Int64, Int32, Int64) -> Unmanaged<CFTypeRef>?
    private typealias EventGetFloatValue = @convention(c) (CFTypeRef, Int32) -> Double

    private static let temperatureEventType: Int64 = 15
    private static let temperatureField = Int32(15 << 16)
    /// Services are looked up again now and then (sensors don't come and go
    /// while the Mac runs, but this is cheap insurance).
    private static let serviceRefreshInterval = 60

    private let copyProperty: ServiceCopyProperty?
    private let copyEvent: ServiceCopyEvent?
    private let getFloatValue: EventGetFloatValue?
    private let copyServices: ClientCopyServices?
    private let client: CFTypeRef?

    private var dieSensors: [CFTypeRef] = []
    private var ssdSensors: [CFTypeRef] = []
    /// Starts at the interval so the first sample looks the services up.
    private var samplesSinceRefresh = TemperatureSampler.serviceRefreshInterval

    init() {
        copyProperty = PrivateSymbols.ioKitFunction("IOHIDServiceClientCopyProperty", as: ServiceCopyProperty.self)
        copyEvent = PrivateSymbols.ioKitFunction("IOHIDServiceClientCopyEvent", as: ServiceCopyEvent.self)
        getFloatValue = PrivateSymbols.ioKitFunction("IOHIDEventGetFloatValue", as: EventGetFloatValue.self)
        copyServices = PrivateSymbols.ioKitFunction("IOHIDEventSystemClientCopyServices", as: ClientCopyServices.self)

        guard let create = PrivateSymbols.ioKitFunction("IOHIDEventSystemClientCreate", as: ClientCreate.self),
              let setMatching = PrivateSymbols.ioKitFunction("IOHIDEventSystemClientSetMatching",
                                                             as: ClientSetMatching.self),
              let client = create(kCFAllocatorDefault)?.takeRetainedValue()
        else {
            client = nil
            return
        }
        // Usage page 0xff00, usage 5: Apple's vendor-defined temperature sensors.
        _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        self.client = client
    }

    func sample() -> ThermalStats {
        refreshServicesIfNeeded()
        return ThermalStats(socCelsius: dieSensors.compactMap(read).max(),
                            ssdCelsius: ssdSensors.compactMap(read).max(),
                            state: Self.thermalStateName(ProcessInfo.processInfo.thermalState))
    }

    private func refreshServicesIfNeeded() {
        guard samplesSinceRefresh >= Self.serviceRefreshInterval else {
            samplesSinceRefresh += 1
            return
        }
        samplesSinceRefresh = 1

        guard let client, let copyServices, let copyProperty,
              let services = copyServices(client)?.takeRetainedValue() as? [CFTypeRef]
        else { return }

        var die: [CFTypeRef] = []
        var ssd: [CFTypeRef] = []
        for service in services {
            guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String
            else { continue }
            if name.contains("tdie") { die.append(service) }
            else if name.hasPrefix("NAND") { ssd.append(service) }
        }
        dieSensors = die
        ssdSensors = ssd
    }

    private func read(_ service: CFTypeRef) -> Double? {
        guard let copyEvent, let getFloatValue,
              let event = copyEvent(service, Self.temperatureEventType, 0, 0)?.takeRetainedValue()
        else { return nil }
        let celsius = getFloatValue(event, Self.temperatureField)
        // Sensors that aren't powered report 0 or nonsense; keep plausible values only.
        return (1...150).contains(celsius) ? (celsius * 10).rounded() / 10 : nil
    }

    private static func thermalStateName(_ state: ProcessInfo.ThermalState) -> String {
        switch state {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "nominal"
        }
    }
}
