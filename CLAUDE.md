# voice-coach

Browser voice coach: play a reference note, sing it, see your pitch against the target in real time.

@~/.claude/personal-repo-rules.md

`AGENTS.md` at the repo root is a symlink to `CLAUDE.md` so Codex/other agents see the same
instructions. Do not replace it with a separate file.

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

## Docs

Durable lessons about this repo go in git:

- **One-line rules** → this file (`CLAUDE.md`), or `CLAUDE.local.md` for machine-specific
  (gitignored).
- **Longer reference docs** (5–300 lines) → `docs/*.md`, with a one-line index entry below.
- **Local-only docs** (not in git) → `docs/local/*.md`.
- **How to use one directory's code** → that directory's `CLAUDE.md` plus an `AGENTS.md` symlink. No
  `README.md` files anywhere: usage lives in `CLAUDE.md` files, results in `docs/`.

See `~/.claude/personal-repo-rules.md` (imported above) for the full convention.

Current docs:
<!-- As docs are added under docs/, list them here, one per line: -->
<!-- - [Title — when to read](docs/foo.md) — short gloss -->
