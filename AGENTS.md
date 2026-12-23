# voice-coach

Browser voice coach: play a reference note, sing it, see your pitch against the target in real time.

@~/.claude/personal-repo-rules.md

## Shipping

Commit straight to `main` and push, without a PR or a review from Robbie. Run `pnpm check` and
verify the change in the running app first.

## Stack

- TypeScript: `pnpm` only (never npm/yarn), `biome` for lint + format (not ESLint/Prettier). Run
  `pnpm check` before shipping.
- This is a browser app built with Vite, vanilla TS, no UI framework. `tsconfig.json` uses
  `moduleResolution: bundler`, not `NodeNext`, because Vite resolves imports.
- Markdown: Prettier, 100 cols, `proseWrap: always`. Prettier is Markdown-only here.
- Tests: none until this repo is roughly > 50k LOC. Verify by running the code, not by adding a test
  suite. If a test would genuinely save time, ask first.
- Secrets/machine-specific env go in `.envrc.local` (gitignored), never `.envrc`.

## Running

- `pnpm dev` (or `prd`) serves on `127.0.0.1:7107`, pinned with `strictPort` in `vite.config.ts`.
  Open `http://voice-coach.localhost/` (Caddy), not the raw port.
- The mic needs a secure context. `*.localhost` counts as one, a LAN IP does not.
- To verify pitch tracking without a human singing, launch Chrome with
  `--use-fake-device-for-media-stream --use-fake-ui-for-media-stream --use-file-for-fake-audio-capture=<wav>`,
  press a note key, and read `#target` and `#you`. A WAV at a known frequency should come back
  within a cent or two.
- The range test (`R`) can be verified the same way: a WAV that loops three adjacent notes, 1.5 s
  each, must come back as exactly that range whichever note it calibrates on.
- To verify the piano's tuning, `import("/src/synth.ts")` in the page, play each note into an
  `OfflineAudioContext`, and run `detectPitch` on the render. Every note from C2 to C6 should be
  within about 4 cents of equal temperament.

## iPhone app (`ios/`)

A native SwiftUI port of the pitch tracker that adds haptics: too high is four crisp clicks, too
low is a dull rumble, silent within ±25 cents (±50 in Easy mode, which doubles every band). Exists because iOS Safari can't vibrate the phone.

- `ios/project.yml` is an XcodeGen spec. Run `xcodegen` in `ios/` to make the gitignored
  `VoiceCoach.xcodeproj`; never edit the project by hand.
- Signing: put `DEVELOPMENT_TEAM = <team id>` in `ios/Local.xcconfig` (gitignored). A free Apple ID
  team works, but its installs expire after 7 days.
- The piano samples are bundled straight from `public/piano`, so there is one copy.
- `PitchDetector.swift`, `Music.swift`, `Feedback.swift` and `SampleRing.swift` use no iOS-only
  APIs. Check them off-device by compiling them with a scratch `main.swift` using plain `swiftc -O`.
- Mic coupling: the phone's own buzz reaches the mic, so `Coach` ignores pitch for the buzz's
  length plus 30 ms after each pulse. It also ignores the mic while the reference piano sounds,
  which it would otherwise hear as perfectly in-tune singing.
- `Lesson.swift` (call-and-response warmups) is also iOS-free and checkable the same way.
- Every mic frame is logged to CSV in the app's `Documents/logs/` (level, detector output, state,
  buzzes). Tune thresholds from these, not guesses. Pull them with
  `xcrun devicectl device copy from --device <udid> --domain-type appDataContainer --domain-identifier dev.robbie.voicecoach --source Documents/logs --destination <dir>`.
- Screenshots without touching the simulator: `xcrun simctl launch <sim> dev.robbie.voicecoach -autoStartLesson YES`
  opens straight into a lesson; `simctl spawn <sim> defaults write dev.robbie.voicecoach mode practice`
  picks the mode.

## Piano samples

`public/piano/<midi>.mp3` is the Salamander Grand Piano V3 by Alexander Holm (CC BY 3.0), in the MP3
set Tone.js hosts at `https://tonejs.github.io/audio/salamander/`. There is one sample every minor
third from C1 (24) to C6 (84). `SAMPLE_SHARP_CENTS` in `src/synth.ts` holds each sample's measured
offset from equal temperament, so re-measure it if the samples are ever replaced.

## Range history

Range test results live in the browser's `localStorage` under `voice-coach:range-history`, per
origin. `voice-coach.localhost` and `127.0.0.1:7107` keep separate histories, and clearing site data
erases them.

## Docs

Durable lessons about this repo go in git:

- **One-line rules** → this file (`AGENTS.md`), or `AGENTS.local.md` for machine-specific
  (gitignored).
- **Longer reference docs** (5–300 lines) → `docs/*.md`, with a one-line index entry below.
- **Local-only docs** (not in git) → `docs/local/*.md`.
- **How to use one directory's code** → that directory's `AGENTS.md`. No
  `README.md` files anywhere: usage lives in `AGENTS.md` files, results in `docs/`.

See `~/.claude/personal-repo-rules.md` (imported above) for the full convention.

Current docs:
<!-- As docs are added under docs/, list them here, one per line: -->
<!-- - [Title — when to read](docs/foo.md) — short gloss -->

## Local instructions

Machine-local, uncommitted instructions go in `AGENTS.local.md` beside this file (gitignored).
Claude Code loads it through the import on the last line. Codex and other agents don't expand
imports: read that file yourself if it exists.

@AGENTS.local.md
