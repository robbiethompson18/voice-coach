import os

/// The newest few thousand mic samples. The audio thread writes, the main thread reads the latest
/// window, the way the web app reads an AnalyserNode. The lock is held only for a copy of a few
/// hundred floats, short enough for the real-time audio thread.
final class SampleRing: @unchecked Sendable {
    private let capacity: Int
    private let storage: UnsafeMutablePointer<Float>
    private let lock = OSAllocatedUnfairLock()
    /// Samples written since the start, so a reader can tell whether anything new arrived.
    private var written = 0

    init(capacity: Int) {
        self.capacity = capacity
        storage = .allocate(capacity: capacity)
        storage.initialize(repeating: 0, count: capacity)
    }

    deinit { storage.deallocate() }

    func write(_ source: UnsafePointer<Float>, count: Int) {
        lock.withLockUnchecked {
            for i in 0..<count { storage[(written + i) % capacity] = source[i] }
            written += count
        }
    }

    /// Copies the newest `destination.count` samples. Returns the running total written, or nil
    /// until enough samples have arrived.
    func readLatest(into destination: UnsafeMutableBufferPointer<Float>) -> Int? {
        lock.withLockUnchecked {
            let count = destination.count
            guard written >= count, count <= capacity else { return nil }
            for i in 0..<count { destination[i] = storage[(written - count + i) % capacity] }
            return written
        }
    }
}
