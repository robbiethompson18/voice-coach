import Accelerate

// A port of src/pitch.ts: fundamental-frequency estimation with the McLeod Pitch Method (McLeod &
// Wyvill, "A Smarter Way to Find Pitch", 2005). A periodic signal looks like itself when shifted by
// one period. The normalized square difference function (NSDF) scores each shift (lag) from -1 to
// 1, and the pitch is the first lag whose peak is nearly as high as the best peak. Taking the first
// rather than the highest is what avoids octave-down errors, since lags of 2 and 3 periods score
// well too.
//
// Same algorithm and constants as the web app. The difference is speed: each lag's correlation is
// one vDSP dot product, and each lag's energy comes from a running sum of squares instead of a
// second loop.

struct PitchEstimate {
    let hz: Double
    /// Height of the chosen NSDF peak, 0 to 1. Near 1 means a clean periodic tone.
    let clarity: Double
}

final class PitchDetector {
    private static let minHz = 60.0
    private static let maxHz = 1200.0
    /// A peak must reach this fraction of the highest peak to be chosen. MPM's "k".
    private static let peakThreshold: Float = 0.9

    /// Quieter windows are skipped as silence. The web app uses 0.01; the iPhone's mic runs with no
    /// automatic gain in measurement mode, so the app sets its own.
    var minRMS = 0.01

    private var nsdf: [Float] = []
    /// squaresBefore[i] is the sum of samples[0..<i] squared.
    private var squaresBefore: [Double] = []

    func detect(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double) -> PitchEstimate? {
        let n = samples.count
        let maxLag = min(Int(sampleRate / Self.minHz), n / 2)
        let minLag = Int(sampleRate / Self.maxHz)
        guard let base = samples.baseAddress, maxLag > minLag + 1 else { return nil }

        if squaresBefore.count != n + 1 { squaresBefore = Array(repeating: 0, count: n + 1) }
        var total = 0.0
        for i in 0..<n {
            squaresBefore[i] = total
            total += Double(base[i]) * Double(base[i])
        }
        squaresBefore[n] = total
        if (total / Double(n)).squareRoot() < minRMS { return nil }

        if nsdf.count != maxLag + 1 { nsdf = Array(repeating: 0, count: maxLag + 1) }
        for lag in 0...maxLag {
            let overlap = n - lag
            var correlation: Float = 0
            vDSP_dotpr(base, 1, base + lag, 1, &correlation, vDSP_Length(overlap))
            // Energy of both overlapping windows: samples[0..<overlap] and samples[lag..<n].
            let energy = squaresBefore[overlap] + (total - squaresBefore[lag])
            nsdf[lag] = energy > 0 ? Float(2 * Double(correlation) / energy) : 0
        }

        // Skip the lobe around lag 0, where the signal trivially matches itself.
        var lag = 1
        while lag < maxLag && nsdf[lag] > 0 { lag += 1 }

        // Collect the highest point of each positive lobe after that.
        var peaks: [Int] = []
        var lobePeak = -1
        while lag < maxLag {
            let value = nsdf[lag]
            if value <= 0 {
                if lobePeak >= minLag { peaks.append(lobePeak) }
                lobePeak = -1
            } else if value > nsdf[lag - 1], value >= nsdf[lag + 1],
                      lobePeak < 0 || value > nsdf[lobePeak] {
                lobePeak = lag
            }
            lag += 1
        }
        if lobePeak >= minLag { peaks.append(lobePeak) }
        guard let highest = peaks.map({ nsdf[$0] }).max(),
              let chosen = peaks.first(where: { nsdf[$0] >= Self.peakThreshold * highest })
        else { return nil }

        // Fit a parabola through the peak and its neighbours to get a sub-sample lag. Without this
        // the resolution at 440 Hz and 48 kHz would be about 16 cents per sample of lag.
        let left = Double(nsdf[chosen - 1])
        let mid = Double(nsdf[chosen])
        let right = Double(nsdf[chosen + 1])
        let curvature = left - 2 * mid + right
        let shift = curvature == 0 ? 0 : 0.5 * (left - right) / curvature
        return PitchEstimate(
            hz: sampleRate / (Double(chosen) + shift),
            clarity: mid - 0.25 * (left - right) * shift
        )
    }
}
