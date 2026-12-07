#!/usr/bin/env bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
SYSTEMD_DIR="${HOME}/.config/systemd/user"
GEMINI_CONFIG="${HOME}/.gemini/config"
HOOKS_FILE="${GEMINI_CONFIG}/hooks.json"
RULES_FILE="${GEMINI_CONFIG}/GEMINI.md"
T3_USERDATA="${HOME}/.t3/userdata"

DRY_RUN=0
UNINSTALL=0
NO_SYSTEMD=0
NO_HOOKS=0
NO_RULES=0
T3_MODE="auto" # auto | standalone | with-t3

for arg in "$@"; do
  case "$arg" in
    --dry-run) DRY_RUN=1 ;;
    --uninstall) UNINSTALL=1 ;;
    --no-systemd) NO_SYSTEMD=1 ;;
    --no-hooks) NO_HOOKS=1 ;;
    --no-rules) NO_RULES=1 ;;
    --standalone|--core-only) T3_MODE="standalone" ;;
    --with-t3) T3_MODE="with-t3" ;;
    -h|--help)
      cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --dry-run     Print planned actions without changing files
  --standalone  Install standalone Antigravity backend (agy-idle-compact, no T3)
  --with-t3     Force T3 Code backend (t3-antigravity-idle-compact + instance sync)
  --no-systemd  Skip systemd user service/timer setup
  --no-hooks    Skip merging entries into ~/.gemini/config/hooks.json
  --no-rules    Skip appending the Work Efficiently block to ~/.gemini/config/GEMINI.md
  --uninstall   Remove installed scripts, systemd units, and hook entries
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

run() {
  if [ "$DRY_RUN" -eq 1 ]; then
    printf '[dry-run] %s\n' "$*"
  else
    "$@"
  fi
}

if [ "$UNINSTALL" -eq 1 ]; then
  if command -v systemctl >/dev/null 2>&1; then
    run systemctl --user disable --now t3-antigravity-idle-compact.timer 2>/dev/null || true
    run systemctl --user disable --now agy-idle-compact.timer 2>/dev/null || true
  fi
  for f in \
    "${SYSTEMD_DIR}/t3-antigravity-idle-compact.service" \
    "${SYSTEMD_DIR}/t3-antigravity-idle-compact.timer" \
    "${SYSTEMD_DIR}/agy-idle-compact.service" \
    "${SYSTEMD_DIR}/agy-idle-compact.timer" \
    "${BIN_DIR}/agy-hook" \
    "${BIN_DIR}/agy-idle-compact" \
    "${BIN_DIR}/t3-antigravity-idle-compact" \
    "${BIN_DIR}/t3-antigravity-sync-instances"; do
    if [ -e "$f" ] || [ -L "$f" ]; then
      run rm -f "$f"
    fi
  done
  if [ -f "$HOOKS_FILE" ]; then
    if [ "$DRY_RUN" -eq 1 ]; then
      echo "[dry-run] remove antigravity-kit entries from ${HOOKS_FILE}"
    else
      python3 - "$HOOKS_FILE" <<'PY'
import json, pathlib, sys
p = pathlib.Path(sys.argv[1])
data = json.loads(p.read_text(encoding="utf-8"))
changed = False
for k in ("agy-superpowers", "agy-high-context-compact", "t3-high-context-compact"):
    if k in data:
        del data[k]
        changed = True
if changed:
    p.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
    print(f"updated {p}")
PY
    fi
  fi
  if command -v systemctl >/dev/null 2>&1; then
    run systemctl --user daemon-reload 2>/dev/null || true
  fi
  echo "Uninstall complete."
  exit 0
fi

WITH_T3=0
if [ "$T3_MODE" = "with-t3" ]; then
  WITH_T3=1
elif [ "$T3_MODE" = "auto" ]; then
  if [ -f "${T3_USERDATA}/statev2.sqlite" ] || [ -d "${T3_USERDATA}/providers/antigravity" ]; then
    WITH_T3=1
  fi
fi

if [ "$WITH_T3" -eq 1 ]; then
  echo "Mode: Antigravity + T3 Code backend"
else
  echo "Mode: Standalone Antigravity backend (native store + agy acp)"
fi

run mkdir -p "$BIN_DIR"
run install -m 0755 "${REPO_DIR}/bin/agy-hook" "${BIN_DIR}/agy-hook"

if [ "$WITH_T3" -eq 1 ]; then
  run install -m 0755 "${REPO_DIR}/bin/t3-antigravity-idle-compact" "${BIN_DIR}/t3-antigravity-idle-compact"
  run install -m 0755 "${REPO_DIR}/bin/t3-antigravity-sync-instances" "${BIN_DIR}/t3-antigravity-sync-instances"
else
  run install -m 0755 "${REPO_DIR}/bin/agy-idle-compact" "${BIN_DIR}/agy-idle-compact"
fi

if [ "$NO_HOOKS" -eq 0 ]; then
  run mkdir -p "$GEMINI_CONFIG"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] merge hooks into ${HOOKS_FILE} (with_t3=${WITH_T3})"
  else
    python3 - "$HOOKS_FILE" "$BIN_DIR" "$WITH_T3" <<'PY'
import json, pathlib, shutil, sys, time

hooks_path = pathlib.Path(sys.argv[1])
bin_dir = pathlib.Path(sys.argv[2])
with_t3 = sys.argv[3] == "1"

if hooks_path.is_file():
    backup = hooks_path.with_name(f"hooks.json.bak-{time.strftime('%Y%m%d-%H%M%S')}")
    shutil.copy2(hooks_path, backup)
    data = json.loads(hooks_path.read_text(encoding="utf-8"))
else:
    data = {}

data["agy-superpowers"] = {
    "SessionStart": [
        {
            "type": "command",
            "command": f"{bin_dir}/agy-hook session-start",
            "timeout": 5,
        }
    ],
    "PreToolUse": [
        {
            "matcher": "run_command",
            "hooks": [
                {
                    "type": "command",
                    "command": f"{bin_dir}/agy-hook pre-tool",
                    "timeout": 5,
                }
            ],
        }
    ],
}

if with_t3:
    data.pop("agy-high-context-compact", None)
    data["t3-high-context-compact"] = {
        "Stop": [
            {
                "type": "command",
                "command": f"{bin_dir}/t3-antigravity-idle-compact --stop-hook",
                "timeout": 5,
            }
        ]
    }
else:
    data.pop("t3-high-context-compact", None)
    data["agy-high-context-compact"] = {
        "Stop": [
            {
                "type": "command",
                "command": f"{bin_dir}/agy-idle-compact --stop-hook",
                "timeout": 5,
            }
        ]
    }

hooks_path.write_text(json.dumps(data, indent=2) + "\n", encoding="utf-8")
print(f"updated {hooks_path}")
PY
  fi
fi

if [ "$NO_RULES" -eq 0 ]; then
  run mkdir -p "$GEMINI_CONFIG"
  if [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] ensure Work Efficiently rule is present in ${RULES_FILE}"
  else
    python3 - "$RULES_FILE" "${REPO_DIR}/examples/GEMINI.md" <<'PY'
import pathlib, sys

rules_path = pathlib.Path(sys.argv[1])
snippet = pathlib.Path(sys.argv[2]).read_text(encoding="utf-8").strip()

if rules_path.exists():
    existing = rules_path.read_text(encoding="utf-8")
    if "## Work Efficiently" in existing:
        print(f"kept {rules_path} (Work Efficiently already present)")
    else:
        sep = "\n\n" if existing.strip() else ""
        target = rules_path.resolve() if rules_path.is_symlink() else rules_path
        target.write_text(existing.rstrip() + sep + snippet + "\n", encoding="utf-8")
        print(f"appended Work Efficiently to {rules_path}")
else:
    rules_path.write_text(snippet + "\n", encoding="utf-8")
    print(f"created {rules_path}")
PY
  fi
fi

if [ "$NO_SYSTEMD" -eq 0 ] && command -v systemctl >/dev/null 2>&1; then
  run mkdir -p "$SYSTEMD_DIR"
  if [ "$WITH_T3" -eq 1 ]; then
    run install -m 0644 "${REPO_DIR}/systemd/t3-antigravity-idle-compact.service" "${SYSTEMD_DIR}/t3-antigravity-idle-compact.service"
    run install -m 0644 "${REPO_DIR}/systemd/t3-antigravity-idle-compact.timer" "${SYSTEMD_DIR}/t3-antigravity-idle-compact.timer"
    run systemctl --user daemon-reload
    run systemctl --user enable --now t3-antigravity-idle-compact.timer
  else
    run install -m 0644 "${REPO_DIR}/systemd/agy-idle-compact.service" "${SYSTEMD_DIR}/agy-idle-compact.service"
    run install -m 0644 "${REPO_DIR}/systemd/agy-idle-compact.timer" "${SYSTEMD_DIR}/agy-idle-compact.timer"
    run systemctl --user daemon-reload
    run systemctl --user enable --now agy-idle-compact.timer
  fi
fi

if [ "$WITH_T3" -eq 1 ]; then
  if [ "$DRY_RUN" -eq 1 ]; then
    "${REPO_DIR}/bin/t3-antigravity-sync-instances" --dry-run
  else
    "${BIN_DIR}/t3-antigravity-sync-instances"
  fi
fi

echo "Install complete."
