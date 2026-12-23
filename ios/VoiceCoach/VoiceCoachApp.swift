import SwiftUI

@main
struct VoiceCoachApp: App {
    @StateObject private var coach = Coach()
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            ContentView(coach: coach)
                .preferredColorScheme(.dark)
                .task { await coach.start() }
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active { coach.resume() } else { coach.flushLog() }
                }
        }
    }
}

enum Palette {
    static let background = Color(red: 0.067, green: 0.078, blue: 0.094)
    static let panel = Color(red: 0.094, green: 0.110, blue: 0.133)
    static let inTune = Color(red: 0.29, green: 0.87, blue: 0.50)
    static let close = Color(red: 0.98, green: 0.80, blue: 0.08)
    static let out = Color(red: 0.97, green: 0.44, blue: 0.44)

    static func color(cents: Double) -> Color {
        switch Tuning(cents: cents) {
        case .inTune: inTune
        case .close: close
        case .out: out
        }
    }
}

struct ContentView: View {
    @ObservedObject var coach: Coach

    var body: some View {
        VStack(spacing: 14) {
            Picker("Mode", selection: $coach.mode) {
                Text("Practice").tag(Mode.practice)
                Text("Lesson").tag(Mode.lesson)
            }
            .pickerStyle(.segmented)
            .disabled(coach.lessonRunning)
            if coach.mode == .lesson {
                LessonPanel(coach: coach)
            } else {
                TargetPicker(coach: coach, title: "Sing this note")
            }
            if let error = coach.micError {
                Text(error).foregroundStyle(Palette.out).frame(maxHeight: .infinity)
            } else if coach.showVisuals {
                Readout(cents: coach.readoutCents, target: coach.activeTarget)
                ZStack(alignment: .top) {
                    TraceView(coach: coach)
                    PulseBanner(lastPulse: coach.lastPulse)
                }
            } else {
                HapticOnlyView(listening: coach.readoutCents != nil)
            }
            Controls(coach: coach)
        }
        .padding()
        .background(Palette.background)
    }
}

/// The note to sing (practice) or start from (lesson). Tap the note to hear it.
struct TargetPicker: View {
    @ObservedObject var coach: Coach
    let title: String

    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(.caption).foregroundStyle(.secondary)
            Button { coach.playTarget() } label: {
                HStack(spacing: 20) {
                    StaffView(midi: coach.target)
                    VStack(spacing: 0) {
                        Text(Music.noteName(coach.target)).font(.system(size: 40, weight: .bold, design: .rounded))
                        Text(String(format: "%.1f Hz", Music.midiToHz(Double(coach.target))))
                            .font(.caption2).foregroundStyle(.secondary)
                        Text("tap to hear").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            .buttonStyle(.plain)
            HStack(spacing: 8) {
                step("Octave", symbol: "chevron.down.2", by: -12)
                step("Lower", symbol: "chevron.down", by: -1)
                step("Higher", symbol: "chevron.up", by: 1)
                step("Octave", symbol: "chevron.up.2", by: 12)
            }
        }
    }

    private func step(_ label: String, symbol: String, by semitones: Int) -> some View {
        Button {
            // C2 to C6, the web app's playable range.
            coach.target = min(84, max(36, coach.target + semitones))
            coach.playTarget()
        } label: {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                Text(label).font(.caption2).lineLimit(1)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

/// Pick a warmup and a starting note, then the app leads: listen, sing, next.
struct LessonPanel: View {
    @ObservedObject var coach: Coach

    var body: some View {
        if let lesson = coach.lessonView, lesson.phase != .done {
            running(lesson)
        } else {
            VStack(spacing: 10) {
                Picker("Exercise", selection: $coach.exerciseID) {
                    ForEach(Exercise.all) { Text($0.name).tag($0.id) }
                }
                .pickerStyle(.segmented)
                if let finished = coach.lessonView {
                    Text("Last lesson: \(finished.hits) of \(finished.totalNotes) notes")
                        .font(.subheadline).foregroundStyle(Palette.inTune)
                }
                TargetPicker(coach: coach, title: "Start on")
                Button { coach.startLesson() } label: {
                    Text("Start lesson").font(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .tint(Palette.inTune)
                .foregroundStyle(.black)
            }
        }
    }

    private func running(_ lesson: LessonRunner) -> some View {
        VStack(spacing: 10) {
            HStack {
                Text("\(lesson.exercise.name) · round \(lesson.round + 1) of \(LessonRunner.rounds)")
                    .font(.subheadline).foregroundStyle(.secondary)
                Spacer()
                Button("Stop") { coach.stopLesson() }.buttonStyle(.bordered)
            }
            NoteChips(lesson: lesson)
            HStack(spacing: 20) {
                StaffView(midi: lesson.currentNote ?? lesson.firstNote)
                Text(lesson.isListening ? "Listen…" : "Sing \(Music.noteName(lesson.currentNote ?? 0))")
                    .font(.title2.bold())
                    .foregroundStyle(lesson.isListening ? Color.secondary : Color.primary)
                    .frame(minWidth: 120)
            }
        }
    }
}

/// This round's notes: green once hit, red if missed, outlined while current.
struct NoteChips: View {
    let lesson: LessonRunner

    var body: some View {
        let results = lesson.results[lesson.round]
        HStack(spacing: 6) {
            ForEach(lesson.exercise.steps.indices, id: \.self) { index in
                let fill: Color = index < results.count
                    ? (results[index] == .missed ? Palette.out : Palette.inTune)
                    : Palette.panel
                Text(Music.noteName(lesson.note(round: lesson.round, index: index)))
                    .font(.caption.bold())
                    .foregroundStyle(index < results.count ? Color.black : Color.primary)
                    .frame(maxWidth: .infinity, minHeight: 30)
                    .background(RoundedRectangle(cornerRadius: 8).fill(fill))
                    .overlay(RoundedRectangle(cornerRadius: 8)
                        .stroke(index == lesson.index ? Color.white : Color.clear, lineWidth: 2))
            }
        }
    }
}

struct Readout: View {
    let cents: Double?
    let target: Int

    var body: some View {
        VStack(spacing: 2) {
            if let cents {
                let rounded = Int(cents.rounded())
                Text("\(rounded > 0 ? "+" : rounded < 0 ? "−" : "")\(abs(rounded))¢")
                    .font(.system(size: 56, weight: .bold, design: .rounded))
                    .foregroundStyle(Palette.color(cents: cents))
                    .monospacedDigit()
                Text(verdict(cents)).font(.headline).foregroundStyle(Palette.color(cents: cents))
            } else {
                Text("—").font(.system(size: 56, weight: .bold, design: .rounded)).foregroundStyle(.secondary)
                Text("sing \(Music.noteName(target))").font(.headline).foregroundStyle(.secondary)
            }
        }
        .frame(height: 100)
    }

    private func verdict(_ cents: Double) -> String {
        switch Tuning(cents: cents).direction {
        case nil: "in tune"
        case .tooHigh: "too high · go down"
        case .tooLow: "too low · go up"
        }
    }
}

/// The pitch over the last few seconds, centered on the target, two semitones each way.
struct TraceView: View {
    @ObservedObject var coach: Coach
    private let spanCents = 200.0

    var body: some View {
        TimelineView(.animation) { timeline in
            Canvas { context, size in
                let now = ProcessInfo.processInfo.systemUptime
                let yOf = { (cents: Double) in
                    size.height / 2 - CGFloat(min(spanCents, max(-spanCents, cents)) / spanCents) * size.height / 2 * 0.95
                }
                let xOf = { (at: TimeInterval) in size.width * CGFloat(1 - (now - at) / Coach.traceSeconds) }
                func band(_ from: Double, _ to: Double, _ color: Color) {
                    context.fill(Path(CGRect(x: 0, y: yOf(to), width: size.width, height: yOf(from) - yOf(to))), with: .color(color))
                }
                context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(Palette.panel))
                band(Tuning.inTuneCents, Tuning.closeCents, Palette.close.opacity(0.18))
                band(-Tuning.closeCents, -Tuning.inTuneCents, Palette.close.opacity(0.18))
                band(-Tuning.inTuneCents, Tuning.inTuneCents, Palette.inTune.opacity(0.18))
                for semitone in [-2, -1, 1, 2] {
                    let y = yOf(Double(semitone) * 100)
                    context.fill(Path(CGRect(x: 0, y: y - 0.5, width: size.width, height: 1)), with: .color(.white.opacity(0.08)))
                    context.draw(Text(Music.noteName(coach.activeTarget + semitone)).font(.caption2).foregroundStyle(.secondary),
                                 at: CGPoint(x: 6, y: y), anchor: .leading)
                }

                var previous: CGPoint?
                var latest: (point: CGPoint, cents: Double)?
                for sample in coach.trace {
                    guard let cents = sample.cents else {
                        previous = nil
                        latest = nil
                        continue
                    }
                    let point = CGPoint(x: xOf(sample.at), y: yOf(cents))
                    if let previous {
                        var segment = Path()
                        segment.move(to: previous)
                        segment.addLine(to: point)
                        context.stroke(segment, with: .color(Palette.color(cents: cents)),
                                       style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    }
                    previous = point
                    latest = (point, cents)
                }
                if let latest {
                    context.fill(Path(ellipseIn: CGRect(x: latest.point.x - 6, y: latest.point.y - 6, width: 12, height: 12)),
                                 with: .color(Palette.color(cents: latest.cents)))
                }
                // Touching the timeline ties this Canvas to the display refresh, so it redraws every frame.
                _ = timeline.date
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }
}

/// Names each buzz as it happens, so you can check the texture against what it means.
struct PulseBanner: View {
    let lastPulse: (pulse: Pulse, at: Date)?
    private let showFor = 0.35

    var body: some View {
        TimelineView(.animation) { timeline in
            if let lastPulse, timeline.date.timeIntervalSince(lastPulse.at) < showFor {
                let high = lastPulse.pulse.direction == .tooHigh
                Text(high ? "▼ TOO HIGH · clicks" : "▲ TOO LOW · rumble")
                    .font(.title3.bold())
                    .padding(.horizontal, 16).padding(.vertical, 8)
                    .background(Capsule().fill(lastPulse.pulse.strong ? Palette.out : Palette.close))
                    .foregroundStyle(.black)
                    .padding(.top, 10)
            }
        }
    }
}

/// With visuals off, the screen only says whether the mic hears you, never how in tune you are.
struct HapticOnlyView: View {
    let listening: Bool

    var body: some View {
        VStack(spacing: 12) {
            Circle()
                .fill(listening ? Color.white.opacity(0.8) : Color.white.opacity(0.15))
                .frame(width: 24, height: 24)
            Text(listening ? "hearing you" : "listening").foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Controls: View {
    @ObservedObject var coach: Coach

    var body: some View {
        VStack(spacing: 12) {
            HStack {
                Button { coach.demo(.tooHigh) } label: {
                    Label("Feel too high", systemImage: "arrow.down").frame(maxWidth: .infinity)
                }
                Button { coach.demo(.tooLow) } label: {
                    Label("Feel too low", systemImage: "arrow.up").frame(maxWidth: .infinity)
                }
            }
            .buttonStyle(.bordered)
            Toggle("Show pitch", isOn: $coach.showVisuals)
            Toggle("Haptics", isOn: $coach.hapticsOn)
            Toggle("Easy mode (green ±50¢, not ±25¢)", isOn: $coach.easyMode)
        }
    }
}
