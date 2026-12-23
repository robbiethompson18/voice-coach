import Foundation

// Call-and-response warmups: the piano plays a note, you sing it back, and once you've held it in
// tune the next note plays. Each round repeats the pattern a half step higher, the way a voice
// teacher walks a warmup up the keyboard. Kept free of UI and audio so it can be checked off-device.

struct Exercise: Identifiable, Hashable {
    let id: String
    let name: String
    /// Semitones above the round's first note.
    let steps: [Int]

    static let all = [
        Exercise(id: "one", name: "One note", steps: [0]),
        Exercise(id: "three", name: "Do-re-mi", steps: [0, 2, 4, 2, 0]),
        Exercise(id: "five", name: "Do to sol", steps: [0, 2, 4, 5, 7, 5, 4, 2, 0]),
    ]
}

enum NoteResult: Equatable {
    /// Seconds from the end of the piano note until you'd held it in tune long enough.
    case hit(seconds: Double)
    case missed
}

enum LessonEvent: Equatable {
    case play(midi: Int)
    case finished
}

struct LessonRunner {
    static let rounds = 5
    /// How long the piano note sounds before singing counts. The mic ignores you meanwhile, since
    /// it would hear the piano as you singing perfectly in tune.
    static let listenSeconds = 1.3
    /// Time in the green band, in total, that passes a note. It needn't be continuous.
    static let holdSeconds = 0.7
    static let giveUpSeconds = 8.0
    /// The longest gap between updates that counts toward the hold, so a stall can't pass a note.
    private static let maxFrameSeconds = 0.05

    enum Phase: Equatable {
        case listening(until: TimeInterval)
        case singing(since: TimeInterval, inTuneSeconds: Double)
        case done
    }

    let exercise: Exercise
    let firstNote: Int
    private(set) var round = 0
    private(set) var index = 0
    private(set) var phase: Phase
    /// One row per round, one entry per note sung so far.
    private(set) var results: [[NoteResult]]
    private var lastUpdate: TimeInterval

    init(exercise: Exercise, firstNote: Int, now: TimeInterval) {
        self.exercise = exercise
        self.firstNote = firstNote
        phase = .listening(until: now + Self.listenSeconds)
        results = [[]]
        lastUpdate = now
    }

    var currentNote: Int? {
        phase == .done ? nil : note(round: round, index: index)
    }

    func note(round: Int, index: Int) -> Int { firstNote + round + exercise.steps[index] }

    var isListening: Bool {
        if case .listening = phase { true } else { false }
    }

    /// `cents` is the sung pitch minus the current note, or nil when nothing is being sung.
    mutating func update(cents: Double?, now: TimeInterval) -> LessonEvent? {
        let elapsed = min(now - lastUpdate, Self.maxFrameSeconds)
        lastUpdate = now
        switch phase {
        case .done:
            return nil
        case .listening(let until):
            if now >= until { phase = .singing(since: now, inTuneSeconds: 0) }
            return nil
        case .singing(let since, var inTune):
            if let cents, abs(cents) <= Tuning.inTuneCents { inTune += elapsed }
            if inTune >= Self.holdSeconds { return advance(.hit(seconds: now - since), now: now) }
            if now - since >= Self.giveUpSeconds { return advance(.missed, now: now) }
            phase = .singing(since: since, inTuneSeconds: inTune)
            return nil
        }
    }

    private mutating func advance(_ result: NoteResult, now: TimeInterval) -> LessonEvent {
        results[round].append(result)
        index += 1
        if index == exercise.steps.count {
            index = 0
            round += 1
            if round == Self.rounds {
                phase = .done
                return .finished
            }
            results.append([])
        }
        phase = .listening(until: now + Self.listenSeconds)
        return .play(midi: note(round: round, index: index))
    }

    var hits: Int {
        results.joined().filter { if case .hit = $0 { true } else { false } }.count
    }

    var totalNotes: Int { Self.rounds * exercise.steps.count }
}
