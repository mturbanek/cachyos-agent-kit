#!/bin/sh
# Install cachyos-agent-kit for the current user. No root needed.
# Re-run after pulling updates; your system skill is never overwritten.
set -eu

cd "$(dirname "$0")"
BIN=$HOME/.local/bin
SKILLS=$HOME/.claude/skills
SHORTCUT=${AGENT_SHORTCUT:-Meta+\`}
NEW_SHORTCUT=${AGENT_NEW_SHORTCUT:-Meta+Alt+\`}
ASK_SHORTCUT=${AGENT_ASK_SHORTCUT:-Meta+Ctrl+\`}
OCR_SHORTCUT=${OCR_SHORTCUT:-Meta+Shift+T}

for dep in claude jq notify-send python3 coredumpctl systemd-run; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done

mkdir -p "$BIN" "$SKILLS" "$HOME/.agents/skills" \
    "$HOME/.config/systemd/user" "$HOME/.config/fish/conf.d" \
    "$HOME/.local/share/applications" "$HOME/.config/agent-kit" \
    "$HOME/.local/share/kio/servicemenus"

install -m755 bin/agent-launch bin/agent-ask bin/crash-watch bin/crash-mute bin/firefox-crash-info \
    bin/agent-shortcut bin/claude-usage bin/update-check bin/update-watch bin/ocr-region \
    bin/agent-focus bin/remind "$BIN/"
for d in claude-agent claude-focus claude-ask ocr-region; do
    sed "s|@BIN@|$BIN|" applications/$d.desktop >"$HOME/.local/share/applications/$d.desktop"
done
# Plasma 6 only loads service menus that are executable.
sed "s|@BIN@|$BIN|" servicemenus/claude-ask.desktop >"$HOME/.local/share/kio/servicemenus/claude-ask.desktop"
chmod 755 "$HOME/.local/share/kio/servicemenus/claude-ask.desktop"
install -m644 fish/agent.fish "$HOME/.config/fish/conf.d/"
install -m644 systemd/crash-watch.service systemd/update-watch.path systemd/update-watch.service \
    "$HOME/.config/systemd/user/"
[ -e "$HOME/.config/agent-kit/update-noise" ] ||
    install -m644 share/update-noise "$HOME/.config/agent-kit/"

# Skills: diagnose-crash and review-update are replaced on every install; the
# system skill is yours to edit, so it is only created from the template if missing.
for s in diagnose-crash review-update; do
    mkdir -p "$SKILLS/$s"
    install -m644 "skills/$s/SKILL.md" "$SKILLS/$s/"
done
mkdir -p "$SKILLS/cachyos-system"
[ -e "$SKILLS/cachyos-system/SKILL.md" ] ||
    install -m644 skills/cachyos-system/SKILL.md.template "$SKILLS/cachyos-system/SKILL.md"

# Share skills with other agents that read ~/.agents/skills.
for s in diagnose-crash review-update cachyos-system; do
    ln -sfn "$SKILLS/$s" "$HOME/.agents/skills/$s"
done

systemctl --user daemon-reload
systemctl --user enable --now crash-watch.service
systemctl --user restart crash-watch.service
# Start update checks from the current end of pacman.log, not its history.
[ -e "${XDG_STATE_HOME:-$HOME/.local/state}/agent-kit/update-check.offset" ] || "$BIN/update-check" --init
systemctl --user enable --now update-watch.path

# KDE must know new launchers before their keys are pressed, or kglobalaccel
# fails to start them and drops the binding.
kbuildsycoca6 >/dev/null 2>&1 || true
"$BIN/agent-shortcut" "$NEW_SHORTCUT" claude-agent.desktop "Claude Code"
"$BIN/agent-shortcut" "$SHORTCUT" claude-focus.desktop "Claude Code (focus)"
"$BIN/agent-shortcut" "$ASK_SHORTCUT" claude-ask.desktop "Ask Claude"
"$BIN/agent-shortcut" "$OCR_SHORTCUT" ocr-region.desktop "Copy Text from Screen"

# Usage widget: add it to a panel via "Add Widgets…" → "Claude Usage".
kpackagetool6 -t Plasma/Applet -u plasmoid >/dev/null 2>&1 ||
    kpackagetool6 -t Plasma/Applet -i plasmoid >/dev/null

echo "Installed. Open a new fish shell for the cx/cxc/cxa abbreviations."
command -v wl-paste >/dev/null ||
    echo "Optional: install wl-clipboard so Ask Claude can take clipboard images (needed for Copy Text)."
command -v tesseract >/dev/null ||
    echo "Optional: install tesseract and tesseract-data-eng for Copy Text from Screen ($OCR_SHORTCUT)."
