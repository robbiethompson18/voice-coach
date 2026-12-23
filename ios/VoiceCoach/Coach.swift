import Accelerate
import AVFoundation
import SwiftUI
import UIKit

enum Mode: String {
    case practice, lesson
}

/// Reads the mic 60 times a second, tracks pitch against the current note, buzzes, and runs lessons.
@MainActor
final class Coach: ObservableObject {
    /// How much history the trace shows.
    static let traceSeconds = 6.0
    /// A note starts once the detector is this sure the sound is periodic. Below it is breath or noise.
    private static let startClarity = 0.9
    /// Once a note has started it holds down to this, since a real voice wobbles below 0.9 mid-note.
    private static let keepClarity = 0.75
    /// A gap this short in the middle of a note is bridged with the last pitch instead of ending it.
    private static let bridgeSeconds = 0.15
    /// About −54 dBFS. The iPhone mic runs with no automatic gain in measurement mode, and in the
    /// first real session the quietest tenth of sung frames sat near −48 dBFS. The clarity gate,
    /// not this, is what keeps noise out: noise frames there scored a median clarity of 0.6.
    private static let minRMS = 0.002
    private static let readoutInterval = 0.1
    /// After a buzz ends, the mic is still ignored this long while the vibration dies down.
    private static let buzzTail = 0.03

    @Published var mode: Mode {
        didSet { UserDefaults.standard.set(mode.rawValue, forKey: "mode") }
    }
    /// The note to sing in practice mode, and the first note of a lesson.
    @Published var target: Int {
        didSet { UserDefaults.standard.set(target, forKey: "target") }
    }
    @Published var exerciseID: String {
        didSet { UserDefaults.standard.set(exerciseID, forKey: "exercise") }
    }
    @Published var showVisuals: Bool {
        didSet { UserDefaults.standard.set(showVisuals, forKey: "showVisuals") }
    }
    @Published var hapticsOn: Bool {
        didSet { UserDefaults.standard.set(hapticsOn, forKey: "hapticsOn") }
    }
    @Published var easyMode: Bool {
        didSet {
            UserDefaults.standard.set(easyMode, forKey: "easyMode")
            Tuning.easy = easyMode
        }
    }
    /// Cents off the current note, refreshed 10 times a second so the number is readable.
    @Published private(set) var readoutCents: Double?
    @Published private(set) var lastPulse: (pulse: Pulse, at: Date)?
    @Published private(set) var micError: String?
    /// A copy of the lesson, republished only when something visible changes, so the screen isn't
    /// rebuilt 60 times a second. Kept after the lesson ends to show the summary.
    @Published private(set) var lessonView: LessonRunner?

    /// Cents off the note that was current at the time; nil where nothing was sung. Read by the
    /// trace view every frame, so it is deliberately not @Published.
    private(set) var trace: [(at: TimeInterval, cents: Double?)] = []

    private let audio = AudioIO()
    private let haptics = Haptics()
    private let detector = PitchDetector()
    private let log = SessionLog()
    private var scheduler = PulseScheduler()
    private var lesson: LessonRunner?
    private var window = [Float](repeating: 0, count: AudioIO.windowSize)
    private var lastWritten = 0
    private var recentVoiced: [Double] = []
    private var lastSung: Double?
    private var lastVoicedAt = -Double.infinity
    private var lastReadoutAt = 0.0
    private var micIgnoredUntil = 0.0
    private var pianoUntil = 0.0
    private var timer: Timer?

    init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [
            "mode": Mode.practice.rawValue, "target": 57, "exercise": Exercise.all[1].id,
            "showVisuals": true, "hapticsOn": true, "easyMode": true,
        ])
        mode = Mode(rawValue: defaults.string(forKey: "mode") ?? "") ?? .practice
        target = defaults.integer(forKey: "target")
        exerciseID = defaults.string(forKey: "exercise") ?? Exercise.all[1].id
        showVisuals = defaults.bool(forKey: "showVisuals")
        hapticsOn = defaults.bool(forKey: "hapticsOn")
        easyMode = defaults.bool(forKey: "easyMode")
        Tuning.easy = easyMode
        detector.minRMS = Self.minRMS
    }

    /// The note being sung against: the lesson's current note, else the practice target.
    var activeTarget: Int { lesson?.currentNote ?? target }

    var lessonRunning: Bool { lesson != nil }

    var exercise: Exercise { Exercise.all.first { $0.id == exerciseID } ?? Exercise.all[1] }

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
        // `simctl launch ... -autoStartLesson YES` opens straight into a lesson, for screenshots.
        if UserDefaults.standard.bool(forKey: "autoStartLesson") {
            mode = .lesson
            startLesson()
        }
    }

    func resume() { audio.resume() }

    /// Called when the app leaves the screen, so the log on disk is complete.
    func flushLog() { log.flush() }

    func playTarget() { play(activeTarget) }

    func startLesson() {
        let lesson = LessonRunner(exercise: exercise, firstNote: target, now: ProcessInfo.processInfo.systemUptime)
        self.lesson = lesson
        lessonView = lesson
        play(target)
    }

    func stopLesson() {
        lesson = nil
        lessonView = nil
    }

    /// For learning the textures: plays one buzz without singing.
    func demo(_ direction: Direction) {
        let pulse = Pulse(direction: direction, strong: true)
        haptics.play(pulse)
        lastPulse = (pulse, Date())
    }

    private func play(_ midi: Int) {
        audio.playPiano(midi)
        pianoUntil = ProcessInfo.processInfo.systemUptime + Piano.noteSeconds + 0.2
    }

    private func tick() {
        let now = ProcessInfo.processInfo.systemUptime
        let written = window.withUnsafeMutableBufferPointer { audio.ring.readLatest(into: $0) }
        guard let written, written != lastWritten else { return }
        lastWritten = written

        var rms: Float = 0
        vDSP_rmsqv(window, 1, &rms, vDSP_Length(window.count))
        let estimate = window.withUnsafeBufferPointer { detector.detect($0, sampleRate: audio.sampleRate) }
        // The mic hears the piano as you singing perfectly in tune, so nothing counts while it plays.
        let pianoPlaying = now < pianoUntil || lesson?.isListening == true
        let sung = pianoPlaying ? nil : track(estimate, now: now)

        let target = activeTarget
        let cents = sung.map { ($0 - Double(target)) * 100 }
        trace.append((now, cents))
        trace.removeFirst(trace.prefix { now - $0.at > Self.traceSeconds }.count)
        if now - lastReadoutAt >= Self.readoutInterval || (cents == nil) != (readoutCents == nil) {
            readoutCents = cents
            lastReadoutAt = now
        }

        if var running = lesson {
            let wasListening = running.isListening
            let event = running.update(cents: cents, now: now)
            lesson = running
            switch event {
            case .play(let midi): play(midi)
            case .finished: lesson = nil
            case nil: break
            }
            if event != nil || wasListening != running.isListening { lessonView = running }
        }

        // While the phone buzzes, the mic hears the buzz, so the scheduler sees nothing new.
        var pulse: Pulse?
        if now >= micIgnoredUntil {
            pulse = scheduler.update(cents: cents, now: now)
            if let pulse, hapticsOn {
                micIgnoredUntil = now + haptics.play(pulse) + Self.buzzTail
                lastPulse = (pulse, Date())
            }
        }

        let state = pianoPlaying ? "piano" : now < micIgnoredUntil ? "buzzing" : sung == nil ? "silent" : "voiced"
        log.record(at: now, rmsDb: 20 * log10(Double(max(rms, 1e-9))), estimate: estimate, sung: sung,
                   target: target, state: state, pulse: hapticsOn ? pulse : nil)
    }

    /// The sung note as a fractional MIDI number, or nil. Starting a note takes a clear reading;
    /// keeping one takes less, and a short gap keeps the last pitch.
    private func track(_ estimate: PitchEstimate?, now: TimeInterval) -> Double? {
        let inNote = now - lastVoicedAt < Self.bridgeSeconds
        if let estimate, estimate.clarity >= (inNote ? Self.keepClarity : Self.startClarity) {
            lastVoicedAt = now
            lastSung = smooth(Music.hzToMidi(estimate.hz))
            return lastSung
        }
        if inNote { return lastSung }
        recentVoiced.removeAll()
        lastSung = nil
        return nil
    }

    /// Median of the last three voiced frames, which removes single-frame octave glitches.
    private func smooth(_ midi: Double) -> Double {
        recentVoiced.append(midi)
        if recentVoiced.count > 3 { recentVoiced.removeFirst() }
        guard recentVoiced.count == 3 else { return midi }
        return recentVoiced.sorted()[1]
    }
}
