# antigravity-kit

Lifecycle hooks, deterministic shell guardrails, local output compression, and optional T3 Code compaction/sync for Antigravity (Gemini).

Works standalone with `agy` CLI, Antigravity 2.0, and Antigravity IDE. Automatically enables extra compaction and multi-account sync tools when T3 Code is detected.

Zero external dependencies (Python 3 stdlib + bash), zero HTTP proxies touching Google OAuth traffic, fail-open hooks.

## Core (works with any Antigravity setup)

Everything in `bin/agy-hook` runs through standard `~/.gemini/config/hooks.json` and does not require T3 Code:

1. **Local shell output compression (`pre-tool` + `run-shrink`)**
   Uses Antigravity's `PreToolUse` `overwrite` on `run_command` to wrap bulky, finite, non-interactive commands (`git log/diff/status`, `go test`, `pytest`, `npm/pnpm/bun`, `rg`, `find`, `docker logs`, `journalctl`, etc.) through `caveman-engine compress --type terminal` before output enters context:
   - No HTTP proxy (safe with Google OAuth).
   - Preserves exact exit codes; skips small outputs (`< 2.5 KB`) and low-compression outputs (`< 12%` saved).
   - Prints a recovery handle (`caveman_retrieve('ccr_...')`) when compressed. Automatically becomes a no-op if `caveman-engine` is not installed.

2. **Deterministic guardrails for `full-access` (`pre-tool`)**
   Enforced in code before `run_command` executes:
   - `deny`: `rm -rf` on critical paths (`/`, `~`, `/etc`, `/usr`, `/var`), direct printing of `.env` / SSH keys / OAuth token files (`.env.example` / `.sample` / `.template` remain allowed).
   - `force_ask`: `git push --force` / `-f`, direct `git push` to `main`/`master`, `git reset --hard`, `git clean -f`, `rm -rf` outside current workspace/`/tmp`/scratch, `docker system/volume prune`, SQL `DROP`/`TRUNCATE`.

3. **Git repo bootstrap on `SessionStart` (`session-start`)**
   When opening a session inside a git repository, injects a compact (~10-15 line) system message with branch, dirty files, last 5 commits, detected stack, and optionally a matching markdown note from `AGY_HOOK_NOTES_DIR`. Completely silent (`{}`) outside git repositories.

4. **Turn-batching rule (`examples/GEMINI.md`)**
   Appends a short `## Work Efficiently` rule to `~/.gemini/config/GEMINI.md` (only if not already present, never overwriting existing rules). Because every turn re-sends the full conversation, batching parallel reads/searches/edits and chaining shell commands cuts round-trips and token burn significantly.

## T3 Code extras (optional, auto-detected)

Installed automatically when `~/.t3/userdata/` is present (or forced with `./install.sh --with-t3`):

5. **Dual-threshold thread compaction (`bin/t3-antigravity-idle-compact`)**
   T3 Code's built-in idle compaction only targets Claude. This script reads `~/.t3/userdata/statev2.sqlite` (read-only) and triggers Antigravity's official `/compact` command via `t3 thread send` on active, top-level, non-settled Antigravity threads:
   - **Idle rule:** `>= 150,000` tokens after `15` minutes of inactivity (catches threads before Gemini's 200k long-context cliff).
   - **High-context rule:** `>= 400,000` tokens compacts right after the turn finishes via a fast (~95 ms) `Stop` hook that schedules a 3-second delayed run (`systemd-run --user` on Linux, detached fallback elsewhere). If you already started a new turn within 3 seconds, it skips cleanly.
   - **Safety gates:** skips `active`, `archived`, `settled` (`settledAt`), `snoozed` (`snoozedUntil`), child/delegated threads, threads with active subagents or pending approvals, and deduplicates per `latestRunId`.

6. **Multi-account T3 instance sync (`bin/t3-antigravity-sync-instances`)**
   When you add another Google account in T3 Code, T3 creates an isolated directory under `~/.t3/userdata/providers/antigravity/<hash>/config/` and symlinks `mcp_config.json` and `skills`, leaving out `GEMINI.md` and `hooks.json`. Run `t3-antigravity-sync-instances` to symlink all shared `~/.gemini/config/` files into every Antigravity instance without overwriting custom files.

## Let your agent install it

Copy-paste this prompt into Antigravity, Claude Code, Codex, or T3 Code (full version in [PROMPT.md](PROMPT.md)):

```text
Clone https://github.com/vittoriocompagno/antigravity-kit and set it up cleanly on this machine.
Check which Antigravity client I use (agy CLI, Antigravity IDE/2.0, and/or T3 Code under ~/.t3/userdata/),
~/.gemini/config/hooks.json, whether caveman-engine is installed, and whether systemd user timers are available.
Run the tests first (`python3 -m unittest discover -s tests -t .`), run `./install.sh` (auto-detects T3 Code;
pass `--core-only` if I do not use T3 Code or `--no-systemd` on macOS), ask me if I want custom thresholds
or AGY_HOOK_NOTES_DIR, and verify everything live.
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
- `./install.sh --core-only` install standalone Antigravity hooks only (no T3 Code scripts/timer)
- `./install.sh --with-t3` force installing T3 Code extras
- `./install.sh --no-systemd` skip systemd user timer setup (e.g. macOS)
- `./install.sh --no-hooks` install scripts without modifying `~/.gemini/config/hooks.json`
- `./install.sh --no-rules` skip appending `## Work Efficiently` to `~/.gemini/config/GEMINI.md`
- `./install.sh --uninstall` cleanly remove scripts, systemd units, and hook entries

## Configuration

All knobs are environment variables (override in `~/.config/systemd/user/t3-antigravity-idle-compact.service` or your shell environment):

| Variable | Default | Purpose |
| --- | --- | --- |
| `AGY_HOOK_SHRINK_BIN` | `~/.caveman/bin/caveman-engine` | Path to `caveman-engine` binary |
| `AGY_HOOK_SHRINK_MIN_BYTES` | `2500` | Skip compression for outputs smaller than this |
| `AGY_HOOK_SHRINK_MIN_SAVING` | `0.12` | Keep raw output if compression saves less than 12% |
| `AGY_HOOK_NOTES_DIR` | *(unset)* | Optional folder of project `.md` notes for `SessionStart` bootstrap |
| `AGY_HOOK_DISABLE_SHRINK` | `0` | Set to `1` to disable command output compression |
| `AGY_HOOK_DISABLE_GUARDRAIL` | `0` | Set to `1` to disable shell guardrails |
| `AGY_HOOK_DISABLE_BOOTSTRAP` | `0` | Set to `1` to disable `SessionStart` repo bootstrap |
| `IDLE_COMPACT_MIN_TOKENS` | `150000` | T3: token threshold for idle compaction |
| `IDLE_COMPACT_MIN_IDLE_SEC` | `900` | T3: minimum idle seconds before idle compaction |
| `IDLE_COMPACT_IMMEDIATE_TOKENS` | `400000` | T3: token threshold for immediate end-of-turn compaction (`0` disables) |
| `IDLE_COMPACT_MAX_IDLE_SEC` | `0` | T3: optional upper idle cap in seconds (`0` = rely on settled/archived) |

## Verification

```bash
# Core hooks
echo '{"toolCall":{"name":"run_command","args":{"CommandLine":"cat .env"}}}' | agy-hook pre-tool

# T3 extras (if installed)
t3-antigravity-idle-compact --dry-run --verbose
t3-antigravity-sync-instances --dry-run
systemctl --user status t3-antigravity-idle-compact.timer
```

## License

MIT
