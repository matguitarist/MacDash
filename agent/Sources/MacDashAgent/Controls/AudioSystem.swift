// Sound output, volume and microphone through Core Audio: the same changes the
// Sound menu makes, so no permission is needed. Called on the server's queue.

import AudioToolbox  // kAudioHardwareServiceDeviceProperty_VirtualMainVolume
import CoreAudio

nonisolated enum AudioSystem {
    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal)
        -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }

    private static func scope(input: Bool) -> AudioObjectPropertyScope {
        input ? kAudioObjectPropertyScopeInput : kAudioObjectPropertyScopeOutput
    }

    // MARK: - Devices

    static func defaultDevice(input: Bool) -> AudioDeviceID? {
        var address = address(input ? kAudioHardwarePropertyDefaultInputDevice : kAudioHardwarePropertyDefaultOutputDevice)
        var device = AudioDeviceID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &device) == noErr,
              device != kAudioObjectUnknown else { return nil }
        return device
    }

    static func setDefaultOutput(_ device: AudioDeviceID) -> Bool {
        var address = address(kAudioHardwarePropertyDefaultOutputDevice)
        var device = device
        return AudioObjectSetPropertyData(system, &address, 0, nil,
                                          UInt32(MemoryLayout<AudioDeviceID>.size), &device) == noErr
    }

    /// Devices that can play sound and aren't hidden (apps' private aggregates are).
    static func outputDevices() -> [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices)
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr, size > 0 else { return [] }
        var devices = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return devices.filter { hasStreams($0, input: false) && uint32($0, kAudioDevicePropertyIsHidden) != 1 }
    }

    static func device(uid: String) -> AudioDeviceID? {
        outputDevices().first { self.uid($0) == uid }
    }

    private static func hasStreams(_ device: AudioDeviceID, input: Bool) -> Bool {
        var address = address(kAudioDevicePropertyStreams, scope(input: input))
        var size: UInt32 = 0
        return AudioObjectGetPropertyDataSize(device, &address, 0, nil, &size) == noErr && size > 0
    }

    static func name(_ device: AudioDeviceID) -> String? { string(device, kAudioObjectPropertyName) }
    static func uid(_ device: AudioDeviceID) -> String? { string(device, kAudioDevicePropertyDeviceUID) }

    private static func string(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector) -> String? {
        var address = address(selector)
        var value: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr, let value else { return nil }
        return value.takeRetainedValue() as String
    }

    private static func uint32(_ device: AudioDeviceID, _ selector: AudioObjectPropertySelector,
                               _ scope: AudioObjectPropertyScope = kAudioObjectPropertyScopeGlobal) -> UInt32? {
        var address = address(selector, scope)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr else { return nil }
        return value
    }

    // MARK: - Volume
    // The "virtual main" volume is what the Sound menu's slider moves, even on
    // devices that only have a volume per channel.

    static func volume(_ device: AudioDeviceID, input: Bool) -> Float32? {
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope(input: input))
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var volume: Float32 = 0
        var size = UInt32(MemoryLayout<Float32>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &volume) == noErr else { return nil }
        return volume
    }

    static func canSetVolume(_ device: AudioDeviceID, input: Bool) -> Bool {
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope(input: input))
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    static func setVolume(_ device: AudioDeviceID, input: Bool, _ value: Float32) -> Bool {
        var address = address(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, scope(input: input))
        var value = min(max(value, 0), 1)
        return AudioObjectSetPropertyData(device, &address, 0, nil,
                                                   UInt32(MemoryLayout<Float32>.size), &value) == noErr
    }

    // MARK: - Mute

    static func isMuted(_ device: AudioDeviceID, input: Bool) -> Bool? {
        uint32(device, kAudioDevicePropertyMute, scope(input: input)).map { $0 != 0 }
    }

    static func canMute(_ device: AudioDeviceID, input: Bool) -> Bool {
        var address = address(kAudioDevicePropertyMute, scope(input: input))
        guard AudioObjectHasProperty(device, &address) else { return false }
        var settable = DarwinBoolean(false)
        return AudioObjectIsPropertySettable(device, &address, &settable) == noErr && settable.boolValue
    }

    static func setMuted(_ device: AudioDeviceID, input: Bool, _ muted: Bool) -> Bool {
        var address = address(kAudioDevicePropertyMute, scope(input: input))
        var value: UInt32 = muted ? 1 : 0
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<UInt32>.size), &value) == noErr
    }
}
