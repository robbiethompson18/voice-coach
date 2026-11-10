const A4_HZ = 440;
const A4_MIDI = 69;
const NOTE_NAMES = [
  "C",
  "C♯",
  "D",
  "D♯",
  "E",
  "F",
  "F♯",
  "G",
  "G♯",
  "A",
  "A♯",
  "B",
];
const BLACK_PITCH_CLASSES = new Set([1, 3, 6, 8, 10]);

// GarageBand-style "musical typing": home row is the white keys, the row above is the black keys.
// Values are semitones above the C of the current octave.
export const KEY_TO_SEMITONE: Record<string, number> = {
  a: 0,
  w: 1,
  s: 2,
  e: 3,
  d: 4,
  f: 5,
  t: 6,
  g: 7,
  y: 8,
  h: 9,
  u: 10,
  j: 11,
  k: 12,
};

const pitchClass = (midi: number) => ((midi % 12) + 12) % 12;

export const midiToHz = (midi: number) => A4_HZ * 2 ** ((midi - A4_MIDI) / 12);

/** Fractional MIDI note number, so 0.01 is one cent. */
export const hzToMidi = (hz: number) => A4_MIDI + 12 * Math.log2(hz / A4_HZ);

export const noteName = (midi: number) =>
  `${NOTE_NAMES[pitchClass(midi)]}${Math.floor(midi / 12) - 1}`;

export const isBlackKey = (midi: number) =>
  BLACK_PITCH_CLASSES.has(pitchClass(midi));
