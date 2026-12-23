import Foundation

// A port of src/music.ts.
enum Music {
    private static let a4Hz = 440.0
    private static let a4Midi = 69.0
    private static let noteNames = ["C", "C♯", "D", "D♯", "E", "F", "F♯", "G", "G♯", "A", "A♯", "B"]

    static func midiToHz(_ midi: Double) -> Double { a4Hz * pow(2, (midi - a4Midi) / 12) }

    /// Fractional MIDI note number, so 0.01 is one cent.
    static func hzToMidi(_ hz: Double) -> Double { a4Midi + 12 * log2(hz / a4Hz) }

    static func noteName(_ midi: Int) -> String {
        let pitchClass = ((midi % 12) + 12) % 12
        return "\(noteNames[pitchClass])\(Int(floor(Double(midi) / 12)) - 1)"
    }
}
