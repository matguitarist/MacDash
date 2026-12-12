// What the phone's Controls page changes: sound output, volume, the microphone,
// keeping the Mac awake, locking it and sleeping its displays. Used only on the
// server's queue.

import CoreAudio
import Foundation
import IOKit.pwr_mgt

nonisolated final class MacControls {
    /// Held while "Keep awake" is on; released when it's turned off or the agent quits.
    private var awakeAssertion: IOPMAssertionID = 0
    /// Microphones with no mute switch are muted by turning their level to 0;
    /// the level they had comes back when they're unmuted.
    private var savedInputLevels: [String: Float32] = [:]

    deinit {
        if awakeAssertion != 0 { IOPMAssertionRelease(awakeAssertion) }
    }

    func state() -> ControlsStats {
        let outputs = AudioSystem.outputDevices().compactMap { device -> AudioDeviceInfo? in
            guard let uid = AudioSystem.uid(device) else { return nil }
            return AudioDeviceInfo(id: uid, name: AudioSystem.name(device) ?? uid)
        }
        let output = AudioSystem.defaultDevice(input: false)
        let input = AudioSystem.defaultDevice(input: true)
        return ControlsStats(
            outputs: outputs,
            output: output.flatMap(AudioSystem.uid),
            volume: output.flatMap { AudioSystem.volume($0, input: false) }.map { (Double($0) * 100).rounded() / 100 },
            muted: output.flatMap { AudioSystem.isMuted($0, input: false) },
            microphone: input.flatMap(AudioSystem.name),
            microphoneMuted: input.map(microphoneMuted),
            keepAwake: awakeAssertion != 0)
    }

    /// Applies one `control` message. Text in failures stays English (PROTOCOL.md).
    func apply(_ message: IncomingEnvelope, runner: ActionRunner,
               completion: @escaping @Sendable (ActionOutcome) -> Void) {
        switch message.name {
        case "output":
            guard let uid = message.device, let device = AudioSystem.device(uid: uid) else {
                return completion(.failure("That sound output is gone"))
            }
            completion(AudioSystem.setDefaultOutput(device) ? .success : .failure("Couldn't change the sound output"))

        case "volume":
            guard let level = message.level, let device = AudioSystem.defaultDevice(input: false),
                  AudioSystem.canSetVolume(device, input: false) else {
                return completion(.failure("This output sets its own volume"))
            }
            // Moving the slider up unmutes, like the volume keys.
            if level > 0, AudioSystem.isMuted(device, input: false) == true {
                _ = AudioSystem.setMuted(device, input: false, false)
            }
            completion(AudioSystem.setVolume(device, input: false, Float32(level))
                       ? .success : .failure("Couldn't change the volume"))

        case "mute":
            guard let on = message.on, let device = AudioSystem.defaultDevice(input: false),
                  AudioSystem.canMute(device, input: false) else {
                return completion(.failure("This output can't be muted"))
            }
            completion(AudioSystem.setMuted(device, input: false, on) ? .success : .failure("Couldn't mute"))

        case "microphone":
            guard let on = message.on, let device = AudioSystem.defaultDevice(input: true) else {
                return completion(.failure("No microphone"))
            }
            completion(setMicrophoneMuted(device, on) ? .success : .failure("This microphone can't be muted"))

        case "keepAwake":
            guard let on = message.on else { return completion(.failure("Malformed message")) }
            completion(setKeepAwake(on) ? .success : .failure("Couldn't keep the Mac awake"))

        case "lockScreen":
            // Control-Command-Q, the Apple menu's Lock Screen.
            completion(runner.postKeyCombo("ctrl+cmd+q"))

        case "sleepDisplays":
            runner.runProcess("/usr/bin/pmset", arguments: ["displaysleepnow"], completion: completion)

        case "mediaPlayPause":
            completion(runner.postMediaKey("playPause"))

        case "mediaNext":
            completion(runner.postMediaKey("next"))

        case "mediaPrevious":
            completion(runner.postMediaKey("previous"))

        default:
            completion(.failure("Unknown control: \(message.name ?? "")"))
        }
    }

    // MARK: - Microphone

    private func microphoneMuted(_ device: AudioDeviceID) -> Bool {
        if AudioSystem.isMuted(device, input: true) == true { return true }
        if let level = AudioSystem.volume(device, input: true), level == 0, AudioSystem.canSetVolume(device, input: true) {
            return true
        }
        return false
    }

    private func setMicrophoneMuted(_ device: AudioDeviceID, _ muted: Bool) -> Bool {
        let uid = AudioSystem.uid(device) ?? ""
        if AudioSystem.canMute(device, input: true) {
            guard AudioSystem.setMuted(device, input: true, muted) else { return false }
            // Unmuting also undoes a level of 0 left by an earlier mute without a switch.
            if !muted, let saved = savedInputLevels.removeValue(forKey: uid) {
                _ = AudioSystem.setVolume(device, input: true, saved)
            }
            return true
        }
        guard AudioSystem.canSetVolume(device, input: true) else { return false }
        if muted {
            if let level = AudioSystem.volume(device, input: true), level > 0 { savedInputLevels[uid] = level }
            return AudioSystem.setVolume(device, input: true, 0)
        }
        return AudioSystem.setVolume(device, input: true, savedInputLevels.removeValue(forKey: uid) ?? 0.75)
    }

    // MARK: - Keep awake

    private func setKeepAwake(_ on: Bool) -> Bool {
        if on, awakeAssertion == 0 {
            var assertion = IOPMAssertionID(0)
            let result = IOPMAssertionCreateWithName("PreventUserIdleSystemSleep" as CFString,
                                                     IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                     "MacDash: kept awake from the phone panel" as CFString,
                                                     &assertion)
            guard result == kIOReturnSuccess else { return false }
            awakeAssertion = assertion
        } else if !on, awakeAssertion != 0 {
            IOPMAssertionRelease(awakeAssertion)
            awakeAssertion = 0
        }
        return true
    }
}
