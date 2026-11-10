// Fundamental-frequency estimation with the McLeod Pitch Method (McLeod & Wyvill, "A Smarter Way
// to Find Pitch", 2005). The idea: a periodic signal looks like itself when shifted by one period.
// The normalized square difference function (NSDF) scores each shift (lag) from -1 to 1, and the
// pitch is the first lag whose peak is nearly as high as the best peak. Taking the first rather
// than the highest is what avoids octave-down errors, since lags of 2 and 3 periods score well too.

export interface PitchEstimate {
  hz: number;
  /** Height of the chosen NSDF peak, 0 to 1. Near 1 means a clean periodic tone. */
  clarity: number;
}

const MIN_HZ = 60;
const MAX_HZ = 1200;
const MIN_RMS = 0.01;
/** A peak must reach this fraction of the highest peak to be chosen. MPM's "k". */
const PEAK_THRESHOLD = 0.9;

let nsdf = new Float32Array(0);

export function detectPitch(
  samples: Float32Array,
  sampleRate: number,
): PitchEstimate | null {
  const n = samples.length;
  const maxLag = Math.min(Math.floor(sampleRate / MIN_HZ), n >> 1);
  const minLag = Math.floor(sampleRate / MAX_HZ);
  if (nsdf.length !== maxLag + 1) nsdf = new Float32Array(maxLag + 1);

  // Typed-array reads are cast to number throughout: indices are in bounds by construction, and
  // noUncheckedIndexedAccess would otherwise type every read as number | undefined.
  for (let lag = 0; lag <= maxLag; lag++) {
    let correlation = 0;
    let energy = 0;
    for (let i = 0; i < n - lag; i++) {
      const a = samples[i] as number;
      const b = samples[i + lag] as number;
      correlation += a * b;
      energy += a * a + b * b;
    }
    if (lag === 0 && Math.sqrt(energy / (2 * n)) < MIN_RMS) return null;
    nsdf[lag] = energy > 0 ? (2 * correlation) / energy : 0;
  }

  // Skip the lobe around lag 0, where the signal trivially matches itself.
  let lag = 1;
  while (lag < maxLag && (nsdf[lag] as number) > 0) lag++;

  // Collect the highest point of each positive lobe after that.
  const peaks: number[] = [];
  let lobePeak = -1;
  for (; lag < maxLag; lag++) {
    const value = nsdf[lag] as number;
    if (value <= 0) {
      if (lobePeak >= minLag) peaks.push(lobePeak);
      lobePeak = -1;
    } else if (
      value > (nsdf[lag - 1] as number) &&
      value >= (nsdf[lag + 1] as number) &&
      (lobePeak < 0 || value > (nsdf[lobePeak] as number))
    ) {
      lobePeak = lag;
    }
  }
  if (lobePeak >= minLag) peaks.push(lobePeak);
  if (peaks.length === 0) return null;

  const highest = Math.max(...peaks.map((peak) => nsdf[peak] as number));
  const chosen = peaks.find(
    (peak) => (nsdf[peak] as number) >= PEAK_THRESHOLD * highest,
  );
  if (chosen === undefined) return null;

  // Fit a parabola through the peak and its neighbours to get a sub-sample lag. Without this the
  // resolution at 440 Hz and 48 kHz would be about 16 cents per sample of lag.
  const left = nsdf[chosen - 1] as number;
  const mid = nsdf[chosen] as number;
  const right = nsdf[chosen + 1] as number;
  const curvature = left - 2 * mid + right;
  const shift = curvature === 0 ? 0 : (0.5 * (left - right)) / curvature;
  return {
    hz: sampleRate / (chosen + shift),
    clarity: mid - 0.25 * (left - right) * shift,
  };
}
