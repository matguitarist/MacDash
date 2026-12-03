// Whether someone is at the Mac, so the phone can rest its screen when nobody is.
// Public CoreGraphics calls; no permission needed.

import CoreGraphics

nonisolated enum PresenceSampler {
    static func sample() -> PresenceStats {
        // kCGAnyInputEventType (~0): keyboard, mouse, trackpad, tablet.
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState,
                                                           eventType: CGEventType(rawValue: ~0)!)
        let session = CGSessionCopyCurrentDictionary() as? [String: Any]
        let locked = (session?["CGSSessionScreenIsLocked"] as? Bool) ?? false
        return PresenceStats(idleSeconds: idle.isFinite ? Int(idle) : 0,
                             screenLocked: locked,
                             displaysAsleep: CGDisplayIsAsleep(CGMainDisplayID()) != 0)
    }
}
