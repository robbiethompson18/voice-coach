import Foundation

/// Every mic frame of a session, as CSV in the app's Documents/logs folder: what the detector saw,
/// what the app decided, and when it buzzed. Visible in the Files app under Voice Coach, and
/// copyable to the Mac with `xcrun devicectl device copy from`, so thresholds can be tuned from
/// real singing instead of guesses.
final class SessionLog {
    private static let header = "t,rms_db,hz,clarity,sung_midi,target,state,pulse\n"
    private let handle: FileHandle?
    private var pending = ""

    init() {
        let folder = URL.documentsDirectory.appending(path: "logs")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)
            .timeSeparator(.omitted))
        let file = folder.appending(path: "\(stamp).csv")
        FileManager.default.createFile(atPath: file.path(), contents: Data(Self.header.utf8))
        handle = try? FileHandle(forWritingTo: file)
        _ = try? handle?.seekToEnd()
    }

    func record(
        at time: TimeInterval, rmsDb: Double, estimate: PitchEstimate?, sung: Double?,
        target: Int, state: String, pulse: Pulse?
    ) {
        let pulseText = pulse.map { "\($0.direction == .tooHigh ? "high" : "low")\($0.strong ? "!" : "")" } ?? ""
        pending += String(format: "%.3f,%.1f,", time, rmsDb)
        pending += estimate.map { String(format: "%.2f,%.3f,", $0.hz, $0.clarity) } ?? ",,"
        pending += sung.map { String(format: "%.3f", $0) } ?? ""
        pending += ",\(target),\(state),\(pulseText)\n"
        if pending.utf8.count > 16_384 { flush() }
    }

    func flush() {
        guard !pending.isEmpty else { return }
        try? handle?.write(contentsOf: Data(pending.utf8))
        pending = ""
    }
}
