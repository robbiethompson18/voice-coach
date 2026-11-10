import { midiToHz } from "./music";

// Harmonic amplitudes for a mellow, roughly piano-like tone. Index 0 is DC and stays 0.
const HARMONICS = [0, 1, 0.5, 0.3, 0.2, 0.12, 0.08, 0.05, 0.03];
const ATTACK_S = 0.008;
/** Level the tone settles to while a key is held, so a held key is a steady reference. */
const SUSTAIN_LEVEL = 0.35;
const DECAY_TIME_CONSTANT_S = 0.6;
const RELEASE_TIME_CONSTANT_S = 0.08;
/** A quick tap still sounds this long, enough to hear the pitch. */
const MIN_NOTE_S = 1;

interface Voice {
  osc: OscillatorNode;
  gain: GainNode;
  startedAt: number;
}

export class Synth {
  private readonly voices = new Map<number, Voice>();
  private readonly wave: PeriodicWave;
  private readonly out: GainNode;

  constructor(private readonly ctx: AudioContext) {
    this.wave = ctx.createPeriodicWave(
      new Float32Array(HARMONICS.length),
      new Float32Array(HARMONICS),
    );
    this.out = ctx.createGain();
    this.out.gain.value = 0.3;
    this.out.connect(ctx.destination);
  }

  noteOn(midi: number) {
    if (this.voices.has(midi)) return;
    const now = this.ctx.currentTime;
    const osc = this.ctx.createOscillator();
    osc.setPeriodicWave(this.wave);
    osc.frequency.value = midiToHz(midi);
    const gain = this.ctx.createGain();
    gain.gain.setValueAtTime(0, now);
    gain.gain.linearRampToValueAtTime(1, now + ATTACK_S);
    gain.gain.setTargetAtTime(
      SUSTAIN_LEVEL,
      now + ATTACK_S,
      DECAY_TIME_CONSTANT_S,
    );
    osc.connect(gain).connect(this.out);
    osc.start(now);
    this.voices.set(midi, { osc, gain, startedAt: now });
  }

  noteOff(midi: number) {
    const voice = this.voices.get(midi);
    if (!voice) return;
    this.voices.delete(midi);
    const releaseAt = Math.max(
      this.ctx.currentTime,
      voice.startedAt + MIN_NOTE_S,
    );
    voice.gain.gain.cancelAndHoldAtTime(releaseAt);
    voice.gain.gain.setTargetAtTime(0, releaseAt, RELEASE_TIME_CONSTANT_S);
    voice.osc.stop(releaseAt + RELEASE_TIME_CONSTANT_S * 8);
  }
}
