import "./style.css";
import {
  hzToMidi,
  isBlackKey,
  KEY_TO_SEMITONE,
  midiToHz,
  noteName,
} from "./music";
import { detectPitch } from "./pitch";
import {
  loadHistory,
  type RangeResult,
  RangeTest,
  saveResult,
} from "./range-test";
import { Synth } from "./synth";

/** How much history the roll shows. */
const WINDOW_MS = 8000;
/** Rows shown above and below the playable octave, for when you overshoot. */
const MARGIN_SEMITONES = 4;
const IN_TUNE_CENTS = 25;
/** Off by more than "in tune" but less than this is "close": a yellow band as wide as the green one on each side of it. */
const CLOSE_CENTS = 75;
/** Below this the detector is looking at breath or noise, not a sung note. */
const MIN_CLARITY = 0.9;
/** 2048 samples is about 43 ms at 48 kHz: 3.5 periods of an 82 Hz low E, which the detector needs. */
const FFT_SIZE = 2048;
const GUTTER_PX = 76;
const READOUT_INTERVAL_MS = 100;
const SILENCE_AFTER_MS = 400;
const MIN_OCTAVE = 1;
const MAX_OCTAVE = 5;

const COLOR = {
  background: "#111418",
  rowWhite: "#181c22",
  rowBlack: "#14171c",
  keyWhite: "#d9dde3",
  keyBlack: "#252a32",
  keyLit: "#facc15",
  noTarget: "#60a5fa",
};
const TUNING_COLOR = { in: "#4ade80", close: "#facc15", out: "#f87171" };

const SEMITONE_TO_KEY = new Map(
  Object.entries(KEY_TO_SEMITONE).map(([key, semitone]) => [semitone, key]),
);

function byId<T extends HTMLElement>(id: string): T {
  const element = document.getElementById(id);
  if (!element) throw new Error(`#${id} is missing from index.html`);
  return element as T;
}

const canvas = byId<HTMLCanvasElement>("roll");
const targetEl = byId("target");
const youEl = byId("you");
const overlay = byId("overlay");
const rangeEl = byId("range");
const hintEl = byId("hint");
const statusEl = byId("status");
const statusTextEl = byId("status-text");
const rangePanel = byId("range-panel");
const g = canvas.getContext("2d");
if (!g) throw new Error("2d canvas is unavailable");

let baseOctave = 3;
let target: number | null = null;
let test: RangeTest | null = null;
/** Keyboard key to the MIDI note it started, so key-up releases the right note after an octave shift. */
const heldKeys = new Map<string, number>();
const trace: { t: number; midi: number | null }[] = [];
const recentVoiced: number[] = [];
const samples = new Float32Array(FFT_SIZE);
let audio: {
  ctx: AudioContext;
  synth: Synth;
  analyser: AnalyserNode | null;
} | null = null;
let lastVoicedAt = 0;
let lastReadoutAt = 0;

const baseMidi = () => 12 * (baseOctave + 1);

/** Browsers only allow audio after a user gesture, so everything starts on the first key or click. */
async function start() {
  if (audio) return;
  const ctx = new AudioContext({ latencyHint: "interactive" });
  audio = { ctx, synth: new Synth(ctx), analyser: null };
  overlay.hidden = true;
  try {
    // The voice-call processing is off because it is tuned for speech and smears pitch.
    const stream = await navigator.mediaDevices.getUserMedia({
      audio: {
        echoCancellation: false,
        noiseSuppression: false,
        autoGainControl: false,
      },
    });
    const analyser = ctx.createAnalyser();
    analyser.fftSize = FFT_SIZE;
    ctx.createMediaStreamSource(stream).connect(analyser);
    audio.analyser = analyser;
  } catch {
    youEl.textContent = "mic blocked: allow it and reload";
  }
}

function setTarget(midi: number | null) {
  target = midi;
  targetEl.textContent =
    midi === null ? "—" : `${noteName(midi)}  ${midiToHz(midi).toFixed(1)} Hz`;
}

const rangeText = (range: RangeResult) =>
  `${noteName(range.low)} – ${noteName(range.high)}`;

function showLatestRange() {
  const latest = loadHistory().at(-1);
  rangeEl.textContent = latest ? rangeText(latest) : "press R";
}
showLatestRange();

function showRangePanel() {
  const history = loadHistory();
  const latest = history.at(-1);
  if (!latest) return;
  const previous = history.at(-2);
  const semitones = latest.high - latest.low;
  const change = previous ? semitones - (previous.high - previous.low) : 0;
  const rows = history
    .slice(-8)
    .reverse()
    .map(
      (past) =>
        `<tr><td>${new Date(past.date).toLocaleDateString()}</td><td>${rangeText(past)}</td><td>${past.high - past.low}</td></tr>`,
    );
  rangePanel.innerHTML = `
    <div class="label">Your range</div>
    <div class="value">${rangeText(latest)}</div>
    <p>${semitones} semitones, ${(semitones / 12).toFixed(1)} octaves${
      previous
        ? ` · ${change < 0 ? "−" : "+"}${Math.abs(change)} vs last test`
        : ""
    }</p>
    <table><tr><th>Date</th><th>Range</th><th>Semitones</th></tr>${rows.join("")}</table>
    <p class="hint"><kbd>R</kbd> test again · <kbd>Esc</kbd> close</p>`;
  rangePanel.hidden = false;
}

function startTest() {
  releaseAllKeys();
  rangePanel.hidden = true;
  hintEl.hidden = true;
  statusEl.hidden = false;
  setTarget(null);
  test = new RangeTest((midi) => {
    setTarget(midi);
    // Follow the note being tested so it stays on screen.
    baseOctave = Math.min(
      MAX_OCTAVE,
      Math.max(MIN_OCTAVE, Math.floor(midi / 12) - 1),
    );
    // On then off is a tap: the synth holds every note for at least a second.
    audio?.synth.noteOn(midi);
    audio?.synth.noteOff(midi);
  });
}

function endTest() {
  if (test?.phase === "done") {
    saveResult({
      date: new Date().toISOString(),
      low: test.low,
      high: test.high,
    });
    showLatestRange();
    showRangePanel();
  }
  test = null;
  hintEl.hidden = false;
  statusEl.hidden = true;
  setTarget(null);
}

function releaseKey(key: string) {
  const midi = heldKeys.get(key);
  if (midi === undefined) return;
  heldKeys.delete(key);
  audio?.synth.noteOff(midi);
}

function releaseAllKeys() {
  for (const key of [...heldKeys.keys()]) releaseKey(key);
}

window.addEventListener("keydown", (event) => {
  if (event.metaKey || event.ctrlKey || event.altKey || event.repeat) return;
  void start();
  const key = event.key.toLowerCase();
  if (key === "r") {
    startTest();
    return;
  }
  if (key === "escape") {
    endTest();
    rangePanel.hidden = true;
    return;
  }
  if (test) {
    if (key === " ") test.replay(performance.now());
    if (key === "n") test.giveUp(performance.now());
    return;
  }
  if (key === "z" || key === "x") {
    releaseAllKeys();
    baseOctave = Math.min(
      MAX_OCTAVE,
      Math.max(MIN_OCTAVE, baseOctave + (key === "z" ? -1 : 1)),
    );
    return;
  }
  const semitone = KEY_TO_SEMITONE[key];
  if (semitone === undefined || heldKeys.has(key)) return;
  const midi = baseMidi() + semitone;
  heldKeys.set(key, midi);
  audio?.synth.noteOn(midi);
  setTarget(midi);
});
window.addEventListener("keyup", (event) =>
  releaseKey(event.key.toLowerCase()),
);
window.addEventListener("blur", releaseAllKeys);
overlay.addEventListener("click", () => void start());

function tuning(midi: number, target: number): "in" | "close" | "out" {
  const cents = Math.abs(midi - target) * 100;
  return cents <= IN_TUNE_CENTS ? "in" : cents <= CLOSE_CENTS ? "close" : "out";
}

/** Median of the last three voiced frames, which removes single-frame octave glitches. */
function smooth(midi: number): number {
  recentVoiced.push(midi);
  if (recentVoiced.length > 3) recentVoiced.shift();
  if (recentVoiced.length < 3) return midi;
  return [...recentVoiced].sort((a, b) => a - b)[1] as number;
}

function updateReadout(sung: number | null, now: number) {
  if (sung === null) {
    if (
      now - lastVoicedAt > SILENCE_AFTER_MS &&
      youEl.dataset.state !== "silent"
    ) {
      youEl.textContent = "—";
      youEl.dataset.state = "silent";
    }
    return;
  }
  lastVoicedAt = now;
  if (now - lastReadoutAt < READOUT_INTERVAL_MS) return;
  lastReadoutAt = now;
  // With no target yet, report the offset from whichever note is nearest.
  const cents = Math.round((sung - (target ?? Math.round(sung))) * 100);
  const state = target === null ? "free" : tuning(sung, target);
  const verdict =
    state === "free"
      ? ""
      : state === "in"
        ? "in tune"
        : cents < 0
          ? "flat"
          : "sharp";
  youEl.textContent = `${noteName(Math.round(sung))}  ${cents < 0 ? "−" : "+"}${Math.abs(cents)}¢  ${verdict}`;
  youEl.dataset.state = state;
}

const traceColor = (midi: number) =>
  target === null ? COLOR.noTarget : TUNING_COLOR[tuning(midi, target)];

function draw(g: CanvasRenderingContext2D, now: number) {
  const dpr = window.devicePixelRatio || 1;
  const width = canvas.clientWidth;
  const height = canvas.clientHeight;
  if (
    canvas.width !== Math.round(width * dpr) ||
    canvas.height !== Math.round(height * dpr)
  ) {
    canvas.width = Math.round(width * dpr);
    canvas.height = Math.round(height * dpr);
  }
  g.setTransform(dpr, 0, 0, dpr, 0, 0);

  // One row per semitone. Pitch is linear in MIDI number, so equal musical intervals are equal
  // heights, and a fractional MIDI value lands between rows.
  const lowest = baseMidi() - MARGIN_SEMITONES;
  const highest = baseMidi() + 12 + MARGIN_SEMITONES;
  const rowHeight = height / (highest - lowest + 1);
  const yOf = (midi: number) => height - (midi - lowest + 0.5) * rowHeight;
  const xOf = (t: number) =>
    GUTTER_PX + (width - GUTTER_PX) * (1 - (now - t) / WINDOW_MS);

  g.fillStyle = COLOR.background;
  g.fillRect(0, 0, width, height);
  g.font = "11px system-ui, sans-serif";
  g.textBaseline = "middle";
  const heldMidis = new Set(heldKeys.values());
  for (let midi = lowest; midi <= highest; midi++) {
    const top = yOf(midi) - rowHeight / 2;
    const black = isBlackKey(midi);
    const lit = heldMidis.has(midi);
    g.fillStyle = black ? COLOR.rowBlack : COLOR.rowWhite;
    g.fillRect(GUTTER_PX, top + 0.5, width - GUTTER_PX, rowHeight - 1);
    g.fillStyle = lit ? COLOR.keyLit : black ? COLOR.keyBlack : COLOR.keyWhite;
    g.fillRect(0, top + 0.5, GUTTER_PX - 3, rowHeight - 1);
    g.fillStyle = lit || !black ? "#1a1d22" : "#aab2bd";
    g.textAlign = "left";
    g.fillText(noteName(midi), 6, yOf(midi));
    const key = SEMITONE_TO_KEY.get(midi - baseMidi());
    if (key) {
      g.textAlign = "right";
      g.fillText(key.toUpperCase(), GUTTER_PX - 10, yOf(midi));
    }
  }

  if (target !== null) {
    const center = target;
    const band = (fromCents: number, toCents: number, fill: string) => {
      g.fillStyle = fill;
      g.fillRect(
        GUTTER_PX,
        yOf(center + toCents / 100),
        width - GUTTER_PX,
        ((toCents - fromCents) / 100) * rowHeight,
      );
    };
    band(IN_TUNE_CENTS, CLOSE_CENTS, "rgb(250 204 21 / 20%)");
    band(-CLOSE_CENTS, -IN_TUNE_CENTS, "rgb(250 204 21 / 20%)");
    band(-IN_TUNE_CENTS, IN_TUNE_CENTS, "rgb(74 222 128 / 18%)");
    g.fillStyle = "rgb(74 222 128 / 70%)";
    g.fillRect(GUTTER_PX, yOf(target) - 0.5, width - GUTTER_PX, 1);
  }

  // A pitch outside the visible rows is pinned just inside the edge. The readout still names the real note.
  const clampedY = (midi: number) =>
    yOf(Math.min(highest + 0.4, Math.max(lowest - 0.4, midi)));
  g.lineWidth = 2.5;
  g.lineCap = "round";
  let previous: { x: number; y: number } | null = null;
  let latest: { x: number; y: number; midi: number } | null = null;
  for (const point of trace) {
    if (point.midi === null) {
      previous = null;
      latest = null;
      continue;
    }
    latest = { x: xOf(point.t), y: clampedY(point.midi), midi: point.midi };
    if (previous) {
      g.strokeStyle = traceColor(point.midi);
      g.beginPath();
      g.moveTo(previous.x, previous.y);
      g.lineTo(latest.x, latest.y);
      g.stroke();
    }
    previous = latest;
  }
  if (latest) {
    g.fillStyle = traceColor(latest.midi);
    g.beginPath();
    g.arc(latest.x, latest.y, 5, 0, 2 * Math.PI);
    g.fill();
  }
}

function frame(g: CanvasRenderingContext2D, now: number) {
  let sung: number | null = null;
  if (audio?.analyser) {
    audio.analyser.getFloatTimeDomainData(samples);
    const estimate = detectPitch(samples, audio.ctx.sampleRate);
    if (estimate && estimate.clarity >= MIN_CLARITY)
      sung = smooth(hzToMidi(estimate.hz));
    else recentVoiced.length = 0;
    trace.push({ t: now, midi: sung });
    while (trace[0] && now - trace[0].t > WINDOW_MS) trace.shift();
  }
  if (test) {
    test.frame(sung, now);
    if (test.phase === "done") endTest();
    else {
      const status = test.status(now);
      if (statusTextEl.textContent !== status)
        statusTextEl.textContent = status;
    }
  }
  updateReadout(sung, now);
  draw(g, now);
  requestAnimationFrame((next) => frame(g, next));
}

requestAnimationFrame((now) => frame(g, now));
