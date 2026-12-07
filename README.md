# antigravity-kit

Lifecycle hooks, deterministic shell guardrails, dual-threshold idle/high-context compaction, and optional local output compression for Antigravity (Gemini).

Works standalone with `agy` CLI, Antigravity 2.0, and Antigravity IDE (no T3 Code required). Automatically switches to the T3 Code compaction backend and multi-account instance sync when T3 Code is detected.

Zero external dependencies (Python 3 stdlib + bash), zero HTTP proxies touching Google OAuth traffic, fail-open hooks. Caveman output compression is completely optional.

## What is included

### Core (works with any Antigravity setup, standalone or T3 Code)

1. **Dual-threshold idle and high-context compaction**
   - **Standalone (`bin/agy-idle-compact`)**: reads Antigravity's native store (`~/.gemini/<app_data_dir>/conversation_summaries.db`, `brain/<id>/.system_generated/logs/transcript.jsonl`, and `annotations/<id>.pbtxt`) and triggers a native `SYSTEM CHECKPOINT` via `agy acp --stdio` (`initialize` -> `session/load` -> `session/prompt "/compact"`).
   - **T3 Code (`bin/t3-antigravity-idle-compact`)**: auto-selected when `~/.t3/userdata/` exists; reads `statev2.sqlite` (respecting `settledAt`, `snoozedUntil`, and active subagents) and sends `/compact` via `t3 thread send`.
   - **Idle rule:** `>= 150,000` tokens after `15` minutes of inactivity (catches sessions before Gemini's 200k long-context cliff). Standalone defaults to a `60`-minute upper idle cap (`AGY_COMPACT_MAX_IDLE_SEC=3600`) so old archived/abandoned CLI chats are left alone; T3 Code disables the upper cap (`0`) and relies on `settled`/`archived`.
   - **High-context rule:** `>= 400,000` tokens compacts right after the turn finishes via a fast `Stop` hook that schedules a 3-second delayed run (`systemd-run --user` on Linux, detached fallback elsewhere). If you already started a new turn within 3 seconds, it skips cleanly.

2. **Deterministic guardrails for `full-access` (`bin/agy-hook pre-tool`)**
   Enforced in code before `run_command` executes:
   - `deny`: `rm -rf` on critical paths (`/`, `~`, `/etc`, `/usr`, `/var`), direct printing of `.env` / SSH keys / OAuth token files (`.env.example` / `.sample` / `.template` remain allowed).
   - `force_ask`: `git push --force` / `-f`, direct `git push` to `main`/`master`, `git reset --hard`, `git clean -f`, `rm -rf` outside current workspace/`/tmp`/scratch, `docker system/volume prune`, SQL `DROP`/`TRUNCATE`.

3. **Git repo bootstrap on `SessionStart` (`bin/agy-hook session-start`)**
   When opening a session inside a git repository, injects a compact (~10-15 line) system message with branch, dirty files, last 5 commits, detected stack, and optionally a matching markdown note from `AGY_HOOK_NOTES_DIR`. Completely silent (`{}`) outside git repositories.

4. **Turn-batching rule (`examples/GEMINI.md`)**
   Appends a short `## Work Efficiently` rule to `~/.gemini/config/GEMINI.md` (only if not already present, never overwriting existing rules). Because every turn re-sends the full conversation, batching parallel reads/searches/edits and chaining shell commands cuts round-trips and token burn.

5. **Optional local shell output compression (`bin/agy-hook pre-tool` + `run-shrink`)**
   **100% optional** (automatically disabled as a clean no-op if `caveman-engine` is not installed). When `caveman-engine` is present, uses Antigravity's `PreToolUse` `overwrite` on `run_command` to wrap bulky, finite, non-interactive commands (`git log/diff/status`, `go test`, `pytest`, `npm/pnpm/bun`, `rg`, `find`, `docker logs`, `journalctl`, etc.) through `caveman-engine compress --type terminal`:
   - No HTTP proxy (safe with Google OAuth).
   - Preserves exact exit codes; passes small outputs (`< 2.5 KB`) and low-compression outputs (`< 12%` saved) through untouched.
   - Emits a recovery handle (`caveman_retrieve('ccr_...')`) when compressed.

### T3 Code extra (auto-enabled when T3 Code is detected)

6. **Multi-account T3 instance sync (`bin/t3-antigravity-sync-instances`)**
   When you add another Google account in T3 Code, T3 creates an isolated directory under `~/.t3/userdata/providers/antigravity/<hash>/config/` and symlinks `mcp_config.json` and `skills`, omitting `GEMINI.md` and `hooks.json`. Run `t3-antigravity-sync-instances` to symlink all shared `~/.gemini/config/` files into every Antigravity instance without overwriting custom files.

## Let your agent install it

Copy-paste this prompt into Antigravity, Claude Code, Codex, or T3 Code (full version in [PROMPT.md](PROMPT.md)):

```text
Clone https://github.com/vittoriocompagno/antigravity-kit and set it up cleanly on this machine.
Check which Antigravity client I use (standalone agy CLI / Antigravity IDE / 2.0, or T3 Code under ~/.t3/userdata/),
~/.gemini/config/hooks.json, ~/.gemini/config/GEMINI.md, whether optional caveman-engine is installed,
and whether systemd user timers are available.
Run the tests first (`python3 -m unittest discover -s tests -t .`), run `./install.sh`
(it auto-selects standalone `agy-idle-compact` vs T3 Code backend; pass `--no-systemd` on macOS or `--no-rules` to skip GEMINI.md),
ask me if I want custom token thresholds or AGY_HOOK_NOTES_DIR, and verify everything with `--dry-run --verbose`.
```

## Manual install

```bash
git clone https://github.com/vittoriocompagno/antigravity-kit.git
cd antigravity-kit
python3 -m unittest discover -s tests -t .
./install.sh
```

Options:
- `./install.sh --dry-run` preview all actions without touching files
- `./install.sh --standalone` force standalone Antigravity backend (`agy-idle-compact`)
- `./install.sh --with-t3` force T3 Code backend (`t3-antigravity-idle-compact` + instance sync)
- `./install.sh --no-systemd` skip systemd user timer setup (e.g. macOS)
- `./install.sh --no-hooks` skip modifying `~/.gemini/config/hooks.json`
- `./install.sh --no-rules` skip appending `## Work Efficiently` to `~/.gemini/config/GEMINI.md`
- `./install.sh --uninstall` cleanly remove scripts, systemd units, and hook entries

## Configuration

All knobs are plain environment variables (override in the systemd user service or your shell environment):

| Variable | Default | Purpose |
| --- | --- | --- |
| `AGY_COMPACT_MIN_TOKENS` | `150000` | Standalone: token threshold for idle compaction |
| `AGY_COMPACT_MIN_IDLE_SEC` | `900` | Standalone: minimum idle seconds before idle compaction |
| `AGY_COMPACT_MAX_IDLE_SEC` | `3600` | Standalone: ignore conversations idle longer than this (`0` disables) |
| `AGY_COMPACT_IMMEDIATE_TOKENS` | `400000` | Standalone: end-of-turn immediate compaction threshold (`0` disables) |
| `AGY_APP_DATA_DIR` | `antigravity-cli` | Standalone store dir under `~/.gemini/` (`antigravity-cli`, `antigravity`, `antigravity-ide`) |
| `IDLE_COMPACT_MIN_TOKENS` | `150000` | T3: token threshold for idle compaction |
| `IDLE_COMPACT_MIN_IDLE_SEC` | `900` | T3: minimum idle seconds before idle compaction |
| `IDLE_COMPACT_IMMEDIATE_TOKENS` | `400000` | T3: end-of-turn immediate compaction threshold (`0` disables) |
| `IDLE_COMPACT_MAX_IDLE_SEC` | `0` | T3: optional upper idle cap (`0` = rely on settled/archived) |
| `AGY_HOOK_SHRINK_BIN` | `~/.caveman/bin/caveman-engine` | Optional `caveman-engine` binary (compression skipped if absent) |
| `AGY_HOOK_SHRINK_MIN_BYTES` | `2500` | Skip compression for outputs smaller than this |
| `AGY_HOOK_SHRINK_MIN_SAVING` | `0.12` | Keep raw output if compression saves less than 12% |
| `AGY_HOOK_NOTES_DIR` | *(unset)* | Optional folder of project `.md` notes for `SessionStart` bootstrap |
| `AGY_HOOK_DISABLE_SHRINK` | `0` | Set to `1` to disable command output compression |
| `AGY_HOOK_DISABLE_GUARDRAIL` | `0` | Set to `1` to disable shell guardrails |
| `AGY_HOOK_DISABLE_BOOTSTRAP` | `0` | Set to `1` to disable `SessionStart` repo bootstrap |

## Verification

```bash
# Guardrail check
echo '{"toolCall":{"name":"run_command","args":{"CommandLine":"cat .env"}}}' | agy-hook pre-tool

# Standalone compaction dry-run
agy-idle-compact --dry-run --verbose

# T3 compaction & instance sync dry-run (when using T3 Code)
t3-antigravity-idle-compact --dry-run --verbose
t3-antigravity-sync-instances --dry-run
```

## License

MIT
