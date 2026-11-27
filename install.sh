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
LAUNCHER_SHORTCUT=${LAUNCHER_SHORTCUT:-Meta+Space}

for dep in claude jq notify-send python3 coredumpctl systemd-run; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done

mkdir -p "$BIN" "$SKILLS" "$HOME/.agents/skills" \
    "$HOME/.config/systemd/user" "$HOME/.config/fish/conf.d" \
    "$HOME/.local/share/applications" "$HOME/.config/agent-kit" \
    "$HOME/.local/share/kio/servicemenus"

install -m755 bin/agent-launch bin/agent-ask bin/crash-watch bin/crash-mute bin/firefox-crash-info \
    bin/agent-shortcut bin/claude-usage bin/update-check bin/update-watch bin/ocr-region \
    bin/agent-focus bin/remind bin/kde-tiling bin/health-check bin/mic-level "$BIN/"
for d in claude-agent claude-focus claude-ask ocr-region; do
    sed "s|@BIN@|$BIN|" applications/$d.desktop >"$HOME/.local/share/applications/$d.desktop"
done
# Plasma 6 only loads service menus that are executable.
sed "s|@BIN@|$BIN|" servicemenus/claude-ask.desktop >"$HOME/.local/share/kio/servicemenus/claude-ask.desktop"
chmod 755 "$HOME/.local/share/kio/servicemenus/claude-ask.desktop"
install -m644 fish/agent.fish "$HOME/.config/fish/conf.d/"
install -m644 systemd/crash-watch.service systemd/update-watch.path systemd/update-watch.service \
    systemd/health-check.service systemd/health-check.timer \
    "$HOME/.config/systemd/user/"

# Launcher (Meta+Space): only with Quickshell. Voice input is the optional voice/install.sh.
LAUNCHER=
if command -v qs >/dev/null; then
    LAUNCHER=1
    install -m755 bin/agent-launcher bin/launcher-emoji bin/launcher-games bin/launcher-peek bin/launcher-sessions "$BIN/"
    mkdir -p "$HOME/.local/share/agent-kit/launcher"
    install -m644 share/launcher/shell.qml "$HOME/.local/share/agent-kit/launcher/"
    # the version in the launcher's footer: CHANGELOG.md's newest "## X.Y.Z" heading
    sed -n 's/^## \([0-9][0-9.]*\).*/\1/p' CHANGELOG.md | head -1 >"$HOME/.local/share/agent-kit/launcher/VERSION"
    mkdir -p "$HOME/.local/share/agent-kit/launcher/sounds"
    install -m644 share/launcher/sounds/*.wav "$HOME/.local/share/agent-kit/launcher/sounds/"
    sed "s|@BIN@|$BIN|" applications/agent-launcher.desktop >"$HOME/.local/share/applications/agent-launcher.desktop"
    install -m644 systemd/agent-launcher.service "$HOME/.config/systemd/user/"
    # Screensaver: installed, not enabled (see README "Screensaver"). The shader
    # is compiled here when qsb is around, else the prebuilt one is used.
    mkdir -p "$HOME/.local/share/agent-kit/screensaver"
    install -m644 share/screensaver/shell.qml "$HOME/.local/share/agent-kit/screensaver/"
    if [ -x /usr/lib/qt6/bin/qsb ]; then
        /usr/lib/qt6/bin/qsb --glsl "100es,120,150" --hlsl 50 --msl 12 \
            -o "$HOME/.local/share/agent-kit/screensaver/aurora.frag.qsb" share/screensaver/aurora.frag
    else
        install -m644 share/screensaver/aurora.frag.qsb "$HOME/.local/share/agent-kit/screensaver/"
    fi
    install -m644 systemd/agent-screensaver.service "$HOME/.config/systemd/user/"
fi
[ -e "$HOME/.config/agent-kit/update-noise" ] ||
    install -m644 share/update-noise "$HOME/.config/agent-kit/"
[ -e "$HOME/.config/agent-kit/health-noise" ] ||
    install -m644 share/health-noise "$HOME/.config/agent-kit/"

# Skills: diagnose-crash and review-update are replaced on every install; the
# system skill is yours to edit, so it is only created from the template if missing.
for s in diagnose-crash review-update review-health; do
    mkdir -p "$SKILLS/$s"
    install -m644 "skills/$s/SKILL.md" "$SKILLS/$s/"
done
mkdir -p "$SKILLS/cachyos-system"
[ -e "$SKILLS/cachyos-system/SKILL.md" ] ||
    install -m644 skills/cachyos-system/SKILL.md.template "$SKILLS/cachyos-system/SKILL.md"

# Share skills with other agents that read ~/.agents/skills.
for s in diagnose-crash review-update review-health cachyos-system; do
    ln -sfn "$SKILLS/$s" "$HOME/.agents/skills/$s"
done

systemctl --user daemon-reload
systemctl --user enable --now crash-watch.service
systemctl --user restart crash-watch.service
# Start update checks from the current end of pacman.log, not its history.
[ -e "${XDG_STATE_HOME:-$HOME/.local/state}/agent-kit/update-check.offset" ] || "$BIN/update-check" --init
systemctl --user enable --now update-watch.path
systemctl --user enable --now health-check.timer
if [ -n "$LAUNCHER" ]; then
    systemctl --user enable agent-launcher.service
    systemctl --user restart agent-launcher.service
    # a running screensaver keeps its old shader cached: restart it to pick up changes
    ! systemctl --user is-active --quiet agent-screensaver.service ||
        systemctl --user restart agent-screensaver.service
fi

# KDE must know new launchers before their keys are pressed, or kglobalaccel
# fails to start them and drops the binding.
kbuildsycoca6 >/dev/null 2>&1 || true
"$BIN/agent-shortcut" "$NEW_SHORTCUT" claude-agent.desktop "Claude Code"
"$BIN/agent-shortcut" "$SHORTCUT" claude-focus.desktop "Claude Code (focus)"
"$BIN/agent-shortcut" "$ASK_SHORTCUT" claude-ask.desktop "Ask Claude"
"$BIN/agent-shortcut" "$OCR_SHORTCUT" ocr-region.desktop "Copy Text from Screen"
[ -z "$LAUNCHER" ] || "$BIN/agent-shortcut" "$LAUNCHER_SHORTCUT" agent-launcher.desktop "Launcher"

# Usage widget: add it to a panel via "Add Widgets…" → "Claude Usage".
kpackagetool6 -t Plasma/Applet -u plasmoid >/dev/null 2>&1 ||
    kpackagetool6 -t Plasma/Applet -i plasmoid >/dev/null

# Slant Alt+Tab switcher: installed, not selected. Pick it in System Settings →
# Window Management → Task Switcher. KWin caches switcher QML until it restarts,
# so an update shows after the next login.
kpackagetool6 -t KWin/WindowSwitcher -u kwin/slant >/dev/null 2>&1 ||
    kpackagetool6 -t KWin/WindowSwitcher -i kwin/slant >/dev/null

echo "Installed. Open a new fish shell for the cx/cxc/cxa abbreviations."
[ "$(kreadconfig6 --file kwinrc --group TabBox --key LayoutName)" = agent-kit-slant ] ||
    echo "Optional: pick \"Slant\" in System Settings → Window Management → Task Switcher for the Alt+Tab switcher."
command -v wl-paste >/dev/null ||
    echo "Optional: install wl-clipboard so Ask Claude can take clipboard images (needed for Copy Text)."
if [ -z "$LAUNCHER" ]; then
    echo "Optional: install quickshell and re-run for the launcher ($LAUNCHER_SHORTCUT)."
else
    command -v qalc >/dev/null ||
        echo "Optional: install libqalculate so the launcher can calculate (= 3 ft to cm, or just 2+2)."
    command -v sqlite3 >/dev/null ||
        echo "Optional: install sqlite so the launcher ranks apps by how often KDE has launched them."
    systemctl --user is-enabled --quiet agent-screensaver.service 2>/dev/null ||
        echo "Optional: an OLED screensaver is installed; see README \"Screensaver\" to turn it on."
    [ -x "$BIN/voxtype" ] ||
        echo "Optional: voice/install.sh adds voice input to the launcher (Alt+Z; ~1.6 GB model)."
fi
command -v tesseract >/dev/null ||
    echo "Optional: install tesseract and tesseract-data-eng for Copy Text from Screen ($OCR_SHORTCUT)."
