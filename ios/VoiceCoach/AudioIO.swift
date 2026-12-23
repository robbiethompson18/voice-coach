import AVFoundation

/// The mic, into a ring buffer, and the reference piano, out of the speaker.
final class AudioIO {
    /// 2048 samples is about 43 ms at 48 kHz: 3.5 periods of an 82 Hz low E, which the detector
    /// needs. Same window as the web app.
    static let windowSize = 2048

    let ring: SampleRing
    private(set) var sampleRate = 48_000.0

    private let engine = AVAudioEngine()
    private let player = AVAudioPlayerNode()
    private let varispeed = AVAudioUnitVarispeed()
    private var pianoNotes: [Int: AVAudioPCMBuffer] = [:]
    private let sink: AVAudioSinkNode
    private var observers: [NSObjectProtocol] = []

    init() {
        // A sink node gets every hardware buffer as it arrives. An installTap would batch them
        // into ~100 ms chunks on iOS, which is too slow for live feedback.
        let ring = SampleRing(capacity: 16_384)
        self.ring = ring
        sink = AVAudioSinkNode { _, frameCount, bufferList in
            let buffers = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: bufferList))
            if let channel0 = buffers.first?.mData?.assumingMemoryBound(to: Float.self) {
                ring.write(channel0, count: Int(frameCount))
            }
            return noErr
        }
    }

    func start() throws {
        let session = AVAudioSession.sharedInstance()
        // .measurement turns off the voice-call processing (echo cancellation, gain control),
        // which is tuned for speech and smears pitch.
        try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
        // iOS mutes haptics while an app records unless it opts in.
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        // Small hardware buffers keep mic-to-buzz latency low: 256 samples is about 5 ms.
        try session.setPreferredIOBufferDuration(0.005)
        try session.setActive(true)

        engine.attach(sink)
        connectMic()

        // The Salamander samples are 44.1 kHz stereo, which an AVAudioFile decodes to this format.
        let pianoFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        engine.attach(player)
        engine.attach(varispeed)
        engine.connect(player, to: varispeed, format: pianoFormat)
        engine.connect(varispeed, to: engine.mainMixerNode, format: pianoFormat)

        // Plugging in headphones or connecting AirPods can change the mic's sample rate, and the
        // sink node can't convert formats, so it is reconnected at the new rate.
        observers.append(NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main
        ) { [weak self] _ in
            self?.connectMic()
            self?.resume()
        })
        observers.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.resume() })

        engine.prepare()
        try engine.start()
    }

    private func connectMic() {
        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        sampleRate = inputFormat.sampleRate
        engine.disconnectNodeInput(sink)
        engine.connect(input, to: sink, format: inputFormat)
    }

    /// Restarts after a phone call or Siri stops the engine.
    func resume() {
        if !engine.isRunning, engine.attachedNodes.contains(sink) { try? engine.start() }
    }

    func playPiano(_ midi: Int) {
        // play() on a stopped engine throws an Objective-C exception, which would crash the app.
        guard engine.isRunning, let note = Piano.note(for: midi), let buffer = loadSample(note.sampleMidi) else { return }
        varispeed.rate = Float(pow(2, note.shiftCents / 1200))
        player.stop()
        player.scheduleBuffer(buffer, at: nil)
        player.play()
    }

    private func loadSample(_ sampleMidi: Int) -> AVAudioPCMBuffer? {
        if let cached = pianoNotes[sampleMidi] { return cached }
        guard let url = Bundle.main.url(forResource: "\(sampleMidi)", withExtension: "mp3", subdirectory: "piano"),
              let file = try? AVAudioFile(forReading: url)
        else { return nil }
        let frames = AVAudioFrameCount(min(Double(file.length), Piano.noteSeconds * file.processingFormat.sampleRate))
        guard let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames),
              (try? file.read(into: buffer, frameCount: frames)) != nil,
              let channels = buffer.floatChannelData
        else { return nil }
        // Fade the cut-off tail so it doesn't click.
        let fadeFrames = Int(Piano.fadeSeconds * file.processingFormat.sampleRate)
        let length = Int(buffer.frameLength)
        for channel in 0..<Int(buffer.format.channelCount) {
            for i in max(0, length - fadeFrames)..<length {
                channels[channel][i] *= Float(length - i) / Float(fadeFrames)
            }
        }
        pianoNotes[sampleMidi] = buffer
        return buffer
    }
}

/// A port of src/synth.ts's sample choice: the Salamander Grand Piano, one sample every minor third
/// from C1 to C6, with notes in between played slightly faster or slower.
enum Piano {
    static let lowestSampleMidi = 24
    static let highestSampleMidi = 84
    static let sampleSpacing = 3
    /// Cents each sample is sharp of equal temperament, lowest first, measured by the web app.
    /// Playback cancels it, since singing is scored against equal temperament.
    static let sampleSharpCents: [Double] = [0, 0, 0, 0, 4, 3, 1, 1, -2, 0, 0, 4, 2, 6, 0, 6, 5, 5, 4, 8, 10]
    /// Short, so the mic can listen again soon: it ignores you while the piano sounds.
    static let noteSeconds = 1.1
    static let fadeSeconds = 0.3

    static func note(for midi: Int) -> (sampleMidi: Int, shiftCents: Double)? {
        let clamped = min(highestSampleMidi, max(lowestSampleMidi, midi))
        let index = Int((Double(clamped - lowestSampleMidi) / Double(sampleSpacing)).rounded())
        guard sampleSharpCents.indices.contains(index) else { return nil }
        let sampleMidi = lowestSampleMidi + index * sampleSpacing
        return (sampleMidi, 100 * Double(midi - sampleMidi) - sampleSharpCents[index])
    }
}
