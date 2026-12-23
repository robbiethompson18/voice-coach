import AVFoundation
import SwiftUI
import UIKit

/// Reads the mic 60 times a second, tracks pitch against the target note, and buzzes.
@MainActor
final class Coach: ObservableObject {
    /// How much history the trace shows.
    static let traceSeconds = 6.0
    /// Below this the detector is looking at breath or noise, not a sung note.
    private static let minClarity = 0.9
    private static let readoutInterval = 0.1
    /// After a buzz ends, the mic is still ignored this long while the vibration dies down.
    private static let buzzTail = 0.03

    @Published var target: Int {
        didSet { UserDefaults.standard.set(target, forKey: "target") }
    }
    @Published var showVisuals: Bool {
        didSet { UserDefaults.standard.set(showVisuals, forKey: "showVisuals") }
    }
    @Published var hapticsOn: Bool {
        didSet { UserDefaults.standard.set(hapticsOn, forKey: "hapticsOn") }
    }
    /// Cents off the target, refreshed 10 times a second so the number is readable.
    @Published private(set) var readoutCents: Double?
    @Published private(set) var lastPulse: (pulse: Pulse, at: Date)?
    @Published private(set) var micError: String?

    /// Fractional MIDI notes; nil where nothing was sung. Read by the trace view every frame,
    /// so it is deliberately not @Published.
    private(set) var trace: [(at: TimeInterval, midi: Double?)] = []

    private let audio = AudioIO()
    private let haptics = Haptics()
    private let detector = PitchDetector()
    private var scheduler = PulseScheduler()
    private var window = [Float](repeating: 0, count: AudioIO.windowSize)
    private var lastWritten = 0
    private var recentVoiced: [Double] = []
    private var lastReadoutAt = 0.0
    private var micIgnoredUntil = 0.0
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: ["target": 57, "showVisuals": true, "hapticsOn": true])
        target = defaults.integer(forKey: "target")
        showVisuals = defaults.bool(forKey: "showVisuals")
        hapticsOn = defaults.bool(forKey: "hapticsOn")
    }

    func start() async {
        guard timer == nil else { return }
        guard await AVAudioApplication.requestRecordPermission() else {
            micError = "Mic access is off. Turn it on in Settings › Voice Coach."
            return
        }
        do {
            try audio.start()
        } catch {
            micError = "Couldn't start the mic: \(error.localizedDescription)"
            return
        }
        UIApplication.shared.isIdleTimerDisabled = true
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func resume() { audio.resume() }

    func playTarget() { audio.playPiano(target) }

    /// For learning the textures: plays one buzz without singing.
    func demo(_ direction: Direction) {
        let pulse = Pulse(direction: direction, strong: true)
        haptics.play(pulse)
        lastPulse = (pulse, Date())
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let written = window.withUnsafeMutableBufferPointer { audio.ring.readLatest(into: $0) }
        guard let written, written != lastWritten else { return }
        lastWritten = written

        let estimate = window.withUnsafeBufferPointer { detector.detect($0, sampleRate: audio.sampleRate) }
        var sung: Double?
        if let estimate, estimate.clarity >= Self.minClarity {
            sung = smooth(Music.hzToMidi(estimate.hz))
        } else {
            recentVoiced.removeAll()
        }

        trace.append((now, sung))
        trace.removeFirst(trace.prefix { now - $0.at > Self.traceSeconds }.count)

        let cents = sung.map { ($0 - Double(target)) * 100 }
        if now - lastReadoutAt >= Self.readoutInterval || (cents == nil) != (readoutCents == nil) {
            readoutCents = cents
            lastReadoutAt = now
        }

        // While the phone buzzes, the mic hears the buzz, so the scheduler sees nothing new.
        guard now >= micIgnoredUntil else { return }
        if let pulse = scheduler.update(cents: cents, now: now), hapticsOn {
            micIgnoredUntil = now + haptics.play(pulse) + Self.buzzTail
            lastPulse = (pulse, Date())
        }
    }

    /// Median of the last three voiced frames, which removes single-frame octave glitches.
    private func smooth(_ midi: Double) -> Double {
        recentVoiced.append(midi)
        if recentVoiced.count > 3 { recentVoiced.removeFirst() }
        guard recentVoiced.count == 3 else { return midi }
        return recentVoiced.sorted()[1]
    }
}
