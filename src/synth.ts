// Salamander Grand Piano samples (public/piano/<midi>.mp3), one every minor third from C1 to C6.
// Notes in between are the nearest sample played slightly faster or slower.
const LOWEST_SAMPLE_MIDI = 24;
const HIGHEST_SAMPLE_MIDI = 84;
const SAMPLE_SPACING = 3;
/**
 * Cents each sample is sharp of equal temperament, lowest first, measured with detectPitch.
 * Real pianos are tuned sharper toward the top, but singing is scored against equal temperament,
 * so playback cancels the difference. The C1 to A1 samples are below the detector's range.
 */
const SAMPLE_SHARP_CENTS = [
  0, 0, 0, 0, 4, 3, 1, 1, -2, 0, 0, 4, 2, 6, 0, 6, 5, 5, 4, 8, 10,
];
/** How fast the damper silences a released note. */
const RELEASE_TIME_CONSTANT_S = 0.1;
/** A quick tap still sounds this long, enough to hear the pitch. */
const MIN_NOTE_S = 1;

const samples = new Map<number, AudioBuffer>();

// An OfflineAudioContext may decode before the first user gesture, so loading starts with the
// page and the samples are ready by the first key press.
async function loadSamples() {
  const decoder = new OfflineAudioContext(2, 1, 44100);
  const loads = [];
  for (
    let midi = LOWEST_SAMPLE_MIDI;
    midi <= HIGHEST_SAMPLE_MIDI;
    midi += SAMPLE_SPACING
  ) {
    loads.push(
      fetch(`/piano/${midi}.mp3`).then(async (response) => {
        if (!response.ok)
          throw new Error(`piano sample ${midi} failed to load`);
        const decoded = await decoder.decodeAudioData(
          await response.arrayBuffer(),
        );
        samples.set(midi, decoded);
      }),
    );
  }
  await Promise.all(loads);
}
void loadSamples();

interface Voice {
  source: AudioBufferSourceNode;
  gain: GainNode;
  startedAt: number;
}

export class Synth {
  private readonly voices = new Map<number, Voice>();

  constructor(private readonly ctx: BaseAudioContext) {}

  /** The note rings and fades like a piano string for as long as it is held. */
  noteOn(midi: number) {
    if (this.voices.has(midi)) return;
    const sampleIndex = Math.round(
      (Math.min(HIGHEST_SAMPLE_MIDI, Math.max(LOWEST_SAMPLE_MIDI, midi)) -
        LOWEST_SAMPLE_MIDI) /
        SAMPLE_SPACING,
    );
    const sampleMidi = LOWEST_SAMPLE_MIDI + sampleIndex * SAMPLE_SPACING;
    const buffer = samples.get(sampleMidi);
    if (!buffer) return;
    const source = this.ctx.createBufferSource();
    source.buffer = buffer;
    const shiftCents =
      100 * (midi - sampleMidi) - (SAMPLE_SHARP_CENTS[sampleIndex] ?? 0);
    source.playbackRate.value = 2 ** (shiftCents / 1200);
    const gain = this.ctx.createGain();
    source.connect(gain).connect(this.ctx.destination);
    source.start();
    this.voices.set(midi, { source, gain, startedAt: this.ctx.currentTime });
  }

  noteOff(midi: number) {
    const voice = this.voices.get(midi);
    if (!voice) return;
    this.voices.delete(midi);
    const releaseAt = Math.max(
      this.ctx.currentTime,
      voice.startedAt + MIN_NOTE_S,
    );
    voice.gain.gain.setTargetAtTime(0, releaseAt, RELEASE_TIME_CONSTANT_S);
    voice.source.stop(releaseAt + RELEASE_TIME_CONSTANT_S * 8);
  }
}
