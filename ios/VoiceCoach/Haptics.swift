import CoreHaptics

/// The two textures. Too high is four crisp, bright clicks; too low is one dull rumble. High is
/// sharp, low is deep.
final class Haptics {
    private var engine: CHHapticEngine?
    private var stopped = false

    init() {
        guard CHHapticEngine.capabilitiesForHardware().supportsHaptics,
              let engine = try? CHHapticEngine()
        else { return }
        engine.playsHapticsOnly = true
        engine.isAutoShutdownEnabled = false
        // The system stops the engine on interruptions and resets it if its server dies.
        engine.resetHandler = { [weak engine] in try? engine?.start() }
        engine.stoppedHandler = { [weak self] _ in DispatchQueue.main.async { self?.stopped = true } }
        try? engine.start()
        self.engine = engine
    }

    /// Plays the pulse and returns how long it lasts, so the caller can ignore the mic meanwhile:
    /// the phone's own buzz reaches the mic and can read as a low note.
    @discardableResult
    func play(_ pulse: Pulse) -> TimeInterval {
        guard let engine else { return 0 }
        let intensity: Float = pulse.strong ? 1.0 : 0.8
        let events: [CHHapticEvent]
        let duration: TimeInterval
        switch pulse.direction {
        case .tooHigh:
            events = [0, 0.045, 0.09, 0.135].map { at in
                CHHapticEvent(eventType: .hapticTransient, parameters: [
                    CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                    CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.9),
                ], relativeTime: at)
            }
            duration = 0.16
        case .tooLow:
            events = [CHHapticEvent(eventType: .hapticContinuous, parameters: [
                CHHapticEventParameter(parameterID: .hapticIntensity, value: intensity),
                CHHapticEventParameter(parameterID: .hapticSharpness, value: 0.2),
            ], relativeTime: 0, duration: 0.2)]
            duration = 0.2
        }
        do {
            if stopped {
                try engine.start()
                stopped = false
            }
            try engine.makePlayer(with: CHHapticPattern(events: events, parameters: [])).start(atTime: CHHapticTimeImmediate)
        } catch {
            return 0
        }
        return duration
    }
}
