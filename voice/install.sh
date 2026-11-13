#!/bin/bash
# Voice input for the launcher: Alt+Z (or the mic) in Meta+Space. Installs
# Voxtype (Whisper large-v3-turbo on the GPU through Vulkan) as a headless
# speech engine: no overlay, no hotkeys, nothing typed. The launcher shows
# when it's listening and gets the transcript through a file.
#
# usage: voice/install.sh       (run ./install.sh first; safe to re-run)
#
# Everything goes in your home directory: the verified Voxtype binary in
# ~/.local/bin, its config, the model (~1.6 GB) and one user service.
# Upgrading from the old dictation add-on removes its hotkeys (Meta+Z family,
# Meta+N), overlays and helpers.

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.1.1
VARIANT=linux-x86_64-vulkan
# Voxtype's CI release-signing key. The AUR voxtype-bin package pins the same
# fingerprint, so the two sources vouch for each other.
FINGERPRINT=9CCF7915B750CAE8B095ED1AA3FC9F33FD209279
MODEL=large-v3-turbo
BIN=$HOME/.local/bin
DATA=${XDG_DATA_HOME:-$HOME/.local/share}
CONFIG=${XDG_CONFIG_HOME:-$HOME/.config}
UNITS=$CONFIG/systemd/user
URL=https://github.com/peteonrails/voxtype/releases/download/v$VERSION

step() { printf '\n\e[1;32m==> %s\e[0m\n' "$*"; }

for dep in curl gpg sha256sum systemctl python3; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done
[ -x "$BIN/agent-launcher" ] || { echo "Run ./install.sh first (it installs the launcher; needs quickshell)." >&2; exit 1; }

step "Voxtype $VERSION: download and verify"
current=$("$BIN/voxtype" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
if [ "$current" = "$VERSION" ]; then
    echo "already installed"
else
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    export GNUPGHOME=$tmp/gnupg
    mkdir -m700 "$GNUPGHOME"
    gpg -q --keyserver hkps://keys.openpgp.org --recv-keys "$FINGERPRINT"
    for f in SHA256SUMS.txt SHA256SUMS.txt.asc; do
        curl -fsSL --proto '=https' -o "$tmp/$f" "$URL/$f"
    done
    gpg -q --verify "$tmp/SHA256SUMS.txt.asc" "$tmp/SHA256SUMS.txt"
    file=voxtype-$VERSION-$VARIANT
    curl -fsSL --proto '=https' -o "$tmp/$file" "$URL/$file"
    curl -fsSL --proto '=https' -o "$tmp/$file.asc" "$URL/$file.asc"
    gpg -q --verify "$tmp/$file.asc" "$tmp/$file"
    (cd "$tmp" && grep -E "  $file\$" SHA256SUMS.txt | sha256sum -c --quiet -)
    install -Dm755 "$tmp/$file" "$BIN/voxtype"
    unset GNUPGHOME
    echo "voxtype: signature and checksum OK"
fi
"$BIN/voxtype" --version

step "Remove the old dictation add-on (if present)"
# Hotkeys first: KDE keeps a binding until it is unregistered.
python3 - <<'PY'
import dbus
try:
    kga = dbus.Interface(dbus.SessionBus().get_object("org.kde.kglobalaccel", "/kglobalaccel"),
                         "org.kde.KGlobalAccel")
except dbus.DBusException:
    raise SystemExit
for d in ("toggle", "clean", "agent", "cancel", "remind"):
    try:
        if kga.unregister(f"dictation-{d}.desktop", "_launch"):
            print(f"unbound dictation-{d}")
    except dbus.DBusException:
        pass
PY
systemctl --user disable --now dictation-hud.service dictation-osd-theme.path dictation-osd-theme.service 2>/dev/null || true
rm -f "$UNITS"/dictation-hud.service "$UNITS"/dictation-osd-theme.path "$UNITS"/dictation-osd-theme.service \
    "$DATA"/applications/dictation-{toggle,clean,agent,cancel,remind}.desktop \
    "$BIN"/dictation-{agent,clean,cancel,status,osd-theme} \
    "$BIN"/voxtype-osd "$BIN"/voxtype-osd-quickshell "$BIN"/voxtype-audio-bridge "$BIN"/voxtype-osd-gtk4
rm -rf "$DATA/agent-kit/dictation-hud" "$DATA/voxtype/quickshell" "$CONFIG/voxtype/osd/plasma"
kbuildsycoca6 >/dev/null 2>&1 || true
echo "done (nothing to do on a fresh install)"

step "Config"
conf=$CONFIG/voxtype/config.toml
template_version=$(grep -oP 'agent-kit-config-version: \K[0-9]+' voice/config.toml)
if [ -e "$conf" ] && grep -q 'written by cachyos-agent-kit' "$conf"; then
    have=$(grep -oP 'agent-kit-config-version: \K[0-9]+' "$conf" || echo 1)
    if (( have < template_version )); then
        mkdir -p "$HOME/.local/state/agent-kit/backups"
        cp "$conf" "$HOME/.local/state/agent-kit/backups/voxtype-config.toml.bak-$(date +%Y%m%d-%H%M%S)"
        install -m644 voice/config.toml "$conf"
        echo "upgraded $conf (v$have -> v$template_version); old copy in ~/.local/state/agent-kit/backups"
    else
        echo "up to date: $conf"
    fi
elif [ -e "$conf" ]; then
    echo "keeping your own $conf (compare with voice/config.toml; set [osd] enabled = false)"
else
    install -Dm644 voice/config.toml "$conf"
    echo "wrote $conf"
fi

step "Model: $MODEL (~1.6 GB, verified by Voxtype)"
"$BIN/voxtype" setup --download --model "$MODEL" --no-post-install

step "Voxtype daemon (user service)"
"$BIN/voxtype" setup systemd
systemctl --user daemon-reload
systemctl --user enable voxtype.service
systemctl --user restart voxtype.service

step "Watchdog for a stuck audio stream (user timer)"
# Voxtype 1.1.1 can get stuck logging POLLERR forever after its output sink
# disappears and returns (TV off during sleep). Checked every minute; restarts
# it at most 3 times in 30 min. See voice/voxtype-watchdog.
install -m755 voice/voxtype-watchdog "$BIN/"
install -m644 voice/voxtype-watchdog.service voice/voxtype-watchdog.timer "$UNITS/"
systemctl --user daemon-reload
systemctl --user enable --now voxtype-watchdog.timer

cat <<'EOF'

Done. Press Meta+Space, then Alt+Z (or click the mic), and say
"open Firefox", "ask Claude why is the sky blue" or "what's 12 times 3".

  Status: voxtype status        Logs: journalctl --user -u voxtype -f
  Watchdog: journalctl --user -u voxtype-watchdog
EOF
