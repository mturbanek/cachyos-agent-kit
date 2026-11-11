#!/bin/bash
# Lighting cues for OpenRGB keyboards and cases (agent-kit add-on).
# No root needed. Safe to re-run.
#
#   - turns on OpenRGB's SDK server (local only, 127.0.0.1) at login, through
#     its own "custom arguments" autostart setting; backs up OpenRGB.json
#   - installs rgb-cues (user service), rgb-cue and the SDK client
#   - adds two Claude Code hooks (UserPromptSubmit, Stop) to ~/.claude/settings.json,
#     backing it up first, so long Claude turns pulse the lights when they finish
#
# Remind, update-check, the health check and the launcher already send their
# cues; they do nothing while rgb-cues isn't running.

set -euo pipefail
cd "$(dirname "$0")/.."
BIN=$HOME/.local/bin
ORGB=$HOME/.config/OpenRGB/OpenRGB.json
SETTINGS=$HOME/.claude/settings.json
ts=$(date +%Y%m%d-%H%M%S)

step() { printf '\n\e[1;32m==> %s\e[0m\n' "$*"; }
for dep in openrgb python3 jq; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done

step "OpenRGB SDK server at login (127.0.0.1 only)"
if [ -f "$ORGB" ]; then
    if python3 - "$ORGB" <<'PY'
import json, sys
p = sys.argv[1]; d = json.load(open(p))
auto = d.setdefault("AutoStart", {})
args = auto.get("custom_arguments", "")
if "--server" in args.split():
    sys.exit(1)
auto["custom_arguments"] = (args + " --server --server-host 127.0.0.1").strip()
json.dump(d, open(p, "w"), indent=4)
PY
    then
        cp "$ORGB" "$ORGB.bak-$ts" 2>/dev/null || true
        echo "enabled (backup: $ORGB.bak-$ts)"
        changed=1
    else
        echo "already enabled"
    fi
else
    echo "OpenRGB hasn't saved settings yet: open it once, enable Start at Login, and re-run." >&2
    exit 1
fi
if [ "${changed:-0}" = 1 ] || ! pgrep -af '^/usr/bin/openrgb.*--server' >/dev/null; then
    args=$(python3 -c 'import json,sys;a=json.load(open(sys.argv[1]))["AutoStart"];print(("--startminimized " if a.get("start_minimized") else "")+a.get("custom_arguments",""))' "$ORGB")
    openrgb --noautoconnect --autostart-enable "$args" >/dev/null 2>&1 || true
    systemctl --user daemon-reload
    if systemctl --user -q is-active app-OpenRGB@autostart.service; then
        echo "restarting OpenRGB so the server starts (lights may flicker once)"
        systemctl --user restart app-OpenRGB@autostart.service
    else
        echo "start OpenRGB (or log out and in) to bring the server up"
    fi
fi

step "rgb-cues service"
install -m755 bin/rgb-cues bin/rgb-cue bin/claude-turn-cue bin/lights "$BIN/"
install -Dm644 bin/openrgb_sdk.py "$HOME/.local/share/agent-kit/python/openrgb_sdk.py"
install -Dm644 systemd/rgb-cues.service "$HOME/.config/systemd/user/rgb-cues.service"
systemctl --user daemon-reload
systemctl --user enable rgb-cues.service
systemctl --user restart rgb-cues.service

step "Claude Code hooks"
mkdir -p "$(dirname "$SETTINGS")"
[ -s "$SETTINGS" ] || echo '{}' >"$SETTINGS"
if jq -e '[.hooks.Stop[]?.hooks[]?.command] | any(test("claude-turn-cue"))' "$SETTINGS" >/dev/null; then
    echo "already present"
else
    cp "$SETTINGS" "$SETTINGS.bak-$ts"
    jq '.hooks.UserPromptSubmit += [{"hooks":[{"type":"command","command":"~/.local/bin/claude-turn-cue start 2>/dev/null || true","timeout":5}]}]
      | .hooks.Stop += [{"hooks":[{"type":"command","command":"~/.local/bin/claude-turn-cue stop 2>/dev/null || true","timeout":5}]}]' \
        "$SETTINGS.bak-$ts" >"$SETTINGS"
    echo "added (backup: $SETTINGS.bak-$ts)"
fi

cat <<'MSG'

Done. Try:  rgb-cue update-ok     (rainbow sweep)
            rgb-cue claude-done   (two accent pulses)
Logs: journalctl --user -u rgb-cues -f      Off: systemctl --user disable --now rgb-cues
MSG
