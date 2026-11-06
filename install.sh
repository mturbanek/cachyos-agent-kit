#!/bin/sh
# Install cachyos-agent-kit for the current user. No root needed.
# Re-run after pulling updates; your system skill is never overwritten.
set -eu

cd "$(dirname "$0")"
BIN=$HOME/.local/bin
SKILLS=$HOME/.claude/skills
SHORTCUT=${AGENT_SHORTCUT:-Meta+\`}

for dep in claude jq notify-send python3 coredumpctl; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done

mkdir -p "$BIN" "$SKILLS" "$HOME/.agents/skills" \
    "$HOME/.config/systemd/user" "$HOME/.config/fish/conf.d" \
    "$HOME/.local/share/applications" "$HOME/.config/agent-kit"

install -m755 bin/agent-launch bin/crash-watch bin/crash-mute bin/firefox-crash-info bin/agent-shortcut bin/claude-usage "$BIN/"
sed "s|@BIN@|$BIN|" applications/claude-agent.desktop >"$HOME/.local/share/applications/claude-agent.desktop"
install -m644 fish/agent.fish "$HOME/.config/fish/conf.d/"
install -m644 systemd/crash-watch.service "$HOME/.config/systemd/user/"

# Skills: diagnose-crash is replaced on every install; the system skill is
# yours to edit, so it is only created from the template if missing.
mkdir -p "$SKILLS/diagnose-crash" "$SKILLS/cachyos-system"
install -m644 skills/diagnose-crash/SKILL.md "$SKILLS/diagnose-crash/"
[ -e "$SKILLS/cachyos-system/SKILL.md" ] ||
    install -m644 skills/cachyos-system/SKILL.md.template "$SKILLS/cachyos-system/SKILL.md"

# Share skills with other agents that read ~/.agents/skills.
for s in diagnose-crash cachyos-system; do
    ln -sfn "$SKILLS/$s" "$HOME/.agents/skills/$s"
done

systemctl --user daemon-reload
systemctl --user enable --now crash-watch.service
systemctl --user restart crash-watch.service

"$BIN/agent-shortcut" "$SHORTCUT"

# Usage widget: add it to a panel via "Add Widgets…" → "Claude Usage".
kpackagetool6 -t Plasma/Applet -u plasmoid >/dev/null 2>&1 ||
    kpackagetool6 -t Plasma/Applet -i plasmoid >/dev/null

echo "Installed. Open a new fish shell for the cx/cxc/cxa abbreviations."
