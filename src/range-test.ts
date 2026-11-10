/** C2. The pitch detector's floor is 60 Hz, just below it. */
const MIN_MIDI = 36;
/** C6, the top piano sample. */
const MAX_MIDI = 84;
/** Within half a semitone, the nearest note to what you sang is the target. */
const TOLERANCE_SEMITONES = 0.5;
const HOLD_MS = 600;
const CALIBRATE_HOLD_MS = 1000;
/**
 * The piano note lasts 1 s. Listening starts only after it has died away, so on speakers the
 * mic can't pass a note by hearing the piano.
 */
const PROMPT_MS = 1300;
const LISTEN_MS = 5000;
const ATTEMPTS = 2;
const HISTORY_KEY = "voice-coach:range-history";

export interface RangeResult {
  /** ISO timestamp. */
  date: string;
  low: number;
  high: number;
}

/** Oldest first. */
export function loadHistory(): RangeResult[] {
  return JSON.parse(localStorage.getItem(HISTORY_KEY) ?? "[]");
}

export function saveResult(result: RangeResult) {
  localStorage.setItem(HISTORY_KEY, JSON.stringify([...loadHistory(), result]));
}

/**
 * A guided range test, the way a voice teacher runs one at the piano. It takes any comfortable
 * note as the starting point, then plays one note at a time for you to sing back, stepping down a
 * semitone per note until you miss one twice, then the same going up from the starting point.
 */
export class RangeTest {
  phase: "calibrate" | "down" | "up" | "done" = "calibrate";
  low = 0;
  high = 0;
  private target = 0;
  private attempt = 1;
  private listenAt = 0;
  /** While calibrating, the pitch the current steady stretch started on. */
  private anchor: number | null = null;
  private heldSince: number | null = null;

  /** `play` sounds the note to sing back. */
  constructor(private readonly play: (midi: number) => void) {}

  /** Feed one pitch reading per animation frame. `sung` is a fractional MIDI note, or null for silence. */
  frame(sung: number | null, now: number) {
    if (this.phase === "done") return;
    if (this.phase === "calibrate") {
      if (
        sung === null ||
        this.anchor === null ||
        Math.abs(sung - this.anchor) > TOLERANCE_SEMITONES
      ) {
        this.anchor = sung;
        this.heldSince = now;
      } else if (now - (this.heldSince ?? now) >= CALIBRATE_HOLD_MS) {
        const start = Math.min(MAX_MIDI, Math.max(MIN_MIDI, Math.round(sung)));
        this.low = start;
        this.high = start;
        this.phase = "down";
        this.promptNext(now);
      }
      return;
    }
    if (now < this.listenAt) return;
    if (sung !== null && Math.abs(sung - this.target) <= TOLERANCE_SEMITONES) {
      this.heldSince ??= now;
      if (now - this.heldSince < HOLD_MS) return;
      if (this.phase === "down") this.low = this.target;
      else this.high = this.target;
      this.promptNext(now);
      return;
    }
    this.heldSince = null;
    if (now - this.listenAt < LISTEN_MS) return;
    if (this.attempt < ATTEMPTS) {
      this.attempt++;
      this.prompt(this.target, now);
    } else {
      this.giveUp(now);
    }
  }

  /** Play the current note again without using up a try. */
  replay(now: number) {
    if (this.phase === "down" || this.phase === "up")
      this.prompt(this.target, now);
  }

  /** The current note is out of reach: that end of the range is settled. */
  giveUp(now: number) {
    if (this.phase === "down") {
      this.phase = "up";
      this.promptNext(now);
    } else if (this.phase === "up") {
      this.phase = "done";
    }
  }

  status(now: number): string {
    if (this.phase === "calibrate")
      return "Range test · sing any comfortable note and hold it";
    const direction = this.phase === "down" ? "going down" : "going up";
    const action =
      now < this.listenAt
        ? "listen"
        : this.attempt > 1
          ? "sing it back, last try"
          : "sing it back";
    return `Range test · ${direction} · ${action}`;
  }

  private promptNext(now: number) {
    const next = this.phase === "down" ? this.low - 1 : this.high + 1;
    if (next < MIN_MIDI || next > MAX_MIDI) {
      this.giveUp(now);
      return;
    }
    this.attempt = 1;
    this.prompt(next, now);
  }

  private prompt(midi: number, now: number) {
    this.target = midi;
    this.listenAt = now + PROMPT_MS;
    this.heldSince = null;
    this.play(midi);
  }
}
