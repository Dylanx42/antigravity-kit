# Agent Setup Prompt

Paste this prompt into your own coding agent (Antigravity, Claude Code, Codex, or T3 Code) to inspect your environment, install only what fits your setup, and verify everything live:

```text
Clone https://github.com/vittoriocompagno/antigravity-kit (or inspect the local checkout) and set it up cleanly on this machine.

Before changing anything, check:
1. Which Antigravity client I use (`agy` CLI, Antigravity IDE/2.0, and/or T3 Code under ~/.t3/userdata/).
2. Whether ~/.gemini/config/hooks.json and ~/.gemini/config/GEMINI.md exist.
3. Whether caveman-engine (~/.caveman/bin/caveman-engine or in PATH) is installed for local shell output compression.
4. If T3 Code is present: how many Antigravity provider instances exist under ~/.t3/userdata/providers/antigravity/ and whether systemd user timers are available.

Then:
- Run the repo test suite first (`python3 -m unittest discover -s tests -t .`).
- Run `./install.sh` (it auto-detects T3 Code and appends the `Work Efficiently` turn-batching rule to `~/.gemini/config/GEMINI.md` if missing; pass `--core-only` if I do not use T3 Code, `--no-systemd` if not on systemd Linux, or `--no-rules` if I want to skip `GEMINI.md`).
- If T3 Code is present, ensure `~/.gemini/config/` (GEMINI.md, hooks.json, mcp_config.json, skills) is synced into every T3 Antigravity instance via `t3-antigravity-sync-instances` without overwriting custom files.
- Ask me if I want to customize:
  - AGY_HOOK_NOTES_DIR (optional markdown notes folder for SessionStart repo bootstrap)
  - IDLE_COMPACT_MIN_TOKENS (default 150000), IDLE_COMPACT_MIN_IDLE_SEC (default 900s), IDLE_COMPACT_IMMEDIATE_TOKENS (default 400000) when using T3 Code
- Verify the installed hooks (and, if T3 Code is present, the systemd timer and `t3-antigravity-idle-compact --dry-run --verbose`), then report concisely what was configured and verified.
```
