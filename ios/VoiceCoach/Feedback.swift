import Foundation

// When to buzz, and which buzz. Kept free of UIKit and Core Haptics so it can be checked off-device.

enum Direction {
    case tooHigh, tooLow
}

/// Normal mode uses the web app's bands: green within ±25 cents, yellow out to ±75, red beyond.
/// Easy mode doubles both, so green means "the nearest piano key is the right one".
enum Tuning {
    /// Set by `Coach` from the Easy mode switch.
    static var easy = false
    static var inTuneCents: Double { easy ? 50 : 25 }
    static var closeCents: Double { easy ? 150 : 75 }

    case inTune
    case close(Direction)
    case out(Direction)

    init(cents: Double) {
        let direction: Direction = cents > 0 ? .tooHigh : .tooLow
        switch abs(cents) {
        case ...Self.inTuneCents: self = .inTune
        case ...Self.closeCents: self = .close(direction)
        default: self = .out(direction)
        }
    }

    var direction: Direction? {
        switch self {
        case .inTune: nil
        case .close(let direction), .out(let direction): direction
        }
    }
}

struct Pulse: Equatable {
    let direction: Direction
    /// Off by more than `Tuning.closeCents`: the red band.
    let strong: Bool
}

/// Buzzes while you are off pitch, repeating every `repeatInterval`, silent while in tune or silent.
/// Decisions use the average pitch over the last `averageWindow`, most of a vibrato cycle, so
/// vibrato centered on the note mostly reads as in tune and vibrato centered sharp reads as sharp.
/// From going off pitch to the first buzz takes `averageWindow + settleTime`, about 0.2 s.
struct PulseScheduler {
    static let averageWindow = 0.15
    /// A direction must hold this long before the first buzz, so a quick scoop into a note is quiet.
    static let settleTime = 0.05
    static let repeatInterval = 0.3

    private var recent: [(at: TimeInterval, cents: Double)] = []
    private var direction: Direction?
    private var directionSince = 0.0
    private var lastPulseAt = -Double.infinity

    /// `cents` is the sung pitch minus the target, or nil when nothing is being sung.
    mutating func update(cents: Double?, now: TimeInterval) -> Pulse? {
        guard let cents else {
            recent.removeAll()
            direction = nil
            return nil
        }
        recent.append((now, cents))
        recent.removeAll { now - $0.at > Self.averageWindow }
        // A fresh note is judged only once it has a full window behind it.
        guard let first = recent.first, now - first.at >= Self.averageWindow - 0.02 else { return nil }
        let average = recent.map(\.cents).reduce(0, +) / Double(recent.count)
        guard let current = Tuning(cents: average).direction else {
            direction = nil
            return nil
        }
        if current != direction {
            direction = current
            directionSince = now
            lastPulseAt = -.infinity
        }
        guard now - directionSince >= Self.settleTime,
              now - lastPulseAt >= Self.repeatInterval
        else { return nil }
        lastPulseAt = now
        return Pulse(direction: current, strong: abs(average) > Tuning.closeCents)
    }
}
