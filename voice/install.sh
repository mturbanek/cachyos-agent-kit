#!/bin/bash
# Local voice dictation for KDE Plasma: Voxtype (Whisper large-v3-turbo on the
# GPU through Vulkan), toggled with global shortcuts, typing through ydotool.
#
# usage: dictation/install.sh
#   Meta+Z        dictate at the cursor         DICTATION_SHORTCUT
#   Meta+Ctrl+Z   dictate, tidied by Claude     DICTATION_CLEAN_SHORTCUT
#   Meta+Alt+Z    speak a prompt to Claude Code DICTATION_AGENT_SHORTCUT
#   Meta+Shift+Z  cancel                        DICTATION_CANCEL_SHORTCUT
#   Meta+N        speak a reminder              DICTATION_REMIND_SHORTCUT
#
# Asks for sudo once, to install ydotool, wl-clipboard and quickshell from
# the repos. Everything else goes in your home directory: the verified
# Voxtype binaries in ~/.local/bin, its config, the model (~1.6 GB), and two
# user services. Safe to re-run.

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.1.1
VARIANT=linux-x86_64-vulkan
# Voxtype's CI release-signing key. The AUR voxtype-bin package pins the same
# fingerprint, so the two sources vouch for each other.
FINGERPRINT=9CCF7915B750CAE8B095ED1AA3FC9F33FD209279
MODEL=large-v3-turbo
SHORTCUT=${DICTATION_SHORTCUT:-Meta+Z}
CLEAN_SHORTCUT=${DICTATION_CLEAN_SHORTCUT:-Meta+Ctrl+Z}
AGENT_SHORTCUT=${DICTATION_AGENT_SHORTCUT:-Meta+Alt+Z}
CANCEL_SHORTCUT=${DICTATION_CANCEL_SHORTCUT:-Meta+Shift+Z}
REMIND_SHORTCUT=${DICTATION_REMIND_SHORTCUT:-Meta+N}
# release asset suffix -> installed name (the OSD launcher finds its frontend beside it)
declare -A BINARIES=([$VARIANT]=voxtype [linux-x86_64-osd]=voxtype-osd
    [linux-x86_64-osd-quickshell]=voxtype-osd-quickshell [linux-x86_64-audio-bridge]=voxtype-audio-bridge)
QML_DIR=${XDG_DATA_HOME:-$HOME/.local/share}/voxtype/quickshell
BIN=$HOME/.local/bin
URL=https://github.com/peteonrails/voxtype/releases/download/v$VERSION

step() { printf '\n\e[1;32m==> %s\e[0m\n' "$*"; }

for dep in curl gpg sha256sum systemctl python3; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done
[ -x "$BIN/agent-shortcut" ] || { echo "Run ./install.sh first (agent-kit provides agent-shortcut)." >&2; exit 1; }

step "Packages: ydotool (typing), wl-clipboard (fallback), quickshell (overlay)"
missing=()
for p in ydotool wl-clipboard quickshell; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
    sudo pacman -S --needed "${missing[@]}"
else
    echo "already installed"
fi

step "Voxtype $VERSION: download and verify"
current=$("$BIN/voxtype" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
need=()
for asset in "${!BINARIES[@]}"; do
    name=${BINARIES[$asset]}
    if [ "$current" != "$VERSION" ] || [ ! -x "$BIN/$name" ]; then need+=("$asset"); fi
done
if (( ${#need[@]} == 0 )); then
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
    for asset in "${need[@]+"${need[@]}"}"; do
        file=voxtype-$VERSION-$asset
        curl -fsSL --proto '=https' -o "$tmp/$file" "$URL/$file"
        curl -fsSL --proto '=https' -o "$tmp/$file.asc" "$URL/$file.asc"
        gpg -q --verify "$tmp/$file.asc" "$tmp/$file"
        (cd "$tmp" && grep -E "  $file\$" SHA256SUMS.txt | sha256sum -c --quiet -)
        install -Dm755 "$tmp/$file" "$BIN/${BINARIES[$asset]}"
        echo "${BINARIES[$asset]}: signature and checksum OK"
    done
    unset GNUPGHOME
fi
"$BIN/voxtype" --version
# The GTK4 overlay was replaced by the Quickshell one in agent-kit 1.6.
rm -f "$BIN/voxtype-osd-gtk4"

step "Overlay QML (from the signed source archive)"
if [ "$(cat "$QML_DIR/.agent-kit-version" 2>/dev/null)" = "$VERSION" ]; then
    echo "already installed"
else
    src=$(mktemp -d)
    export GNUPGHOME=$src/gnupg
    mkdir -m700 "$GNUPGHOME"
    gpg -q --keyserver hkps://keys.openpgp.org --recv-keys "$FINGERPRINT"
    curl -fsSL --proto '=https' -o "$src/voxtype-$VERSION.tar.gz" \
        "https://github.com/peteonrails/voxtype/archive/refs/tags/v$VERSION.tar.gz"
    curl -fsSL --proto '=https' -o "$src/voxtype-$VERSION.tar.gz.asc" "$URL/voxtype-$VERSION.tar.gz.asc"
    gpg -q --verify "$src/voxtype-$VERSION.tar.gz.asc" "$src/voxtype-$VERSION.tar.gz"
    unset GNUPGHOME
    tar -xzf "$src/voxtype-$VERSION.tar.gz" -C "$src" "voxtype-$VERSION/quickshell"
    rm -rf "$QML_DIR"
    mkdir -p "$(dirname "$QML_DIR")"
    cp -r "$src/voxtype-$VERSION/quickshell" "$QML_DIR"
    echo "$VERSION" >"$QML_DIR/.agent-kit-version"
    rm -rf "$src"
    echo "signature OK, installed to $QML_DIR"
fi

step "Config"
conf=${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml
template_version=$(grep -oP 'agent-kit-config-version: \K[0-9]+' dictation/config.toml)
if [ -e "$conf" ] && grep -q 'written by cachyos-agent-kit' "$conf"; then
    have=$(grep -oP 'agent-kit-config-version: \K[0-9]+' "$conf" || echo 1)
    if (( have < template_version )); then
        cp "$conf" "$conf.bak-$(date +%Y%m%d-%H%M%S)"
        install -m644 dictation/config.toml "$conf"
        echo "upgraded $conf (v$have -> v$template_version); old copy kept as .bak-*"
    else
        echo "up to date: $conf"
    fi
elif [ -e "$conf" ]; then
    echo "keeping your own $conf (compare with dictation/config.toml)"
else
    install -Dm644 dictation/config.toml "$conf"
    echo "wrote $conf"
fi

step "Overlay colors from your Plasma color scheme"
install -m755 bin/dictation-osd-theme "$BIN/"
"$BIN/dictation-osd-theme"
install -m644 systemd/dictation-osd-theme.path systemd/dictation-osd-theme.service \
    "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable --now dictation-osd-theme.path

step "Dictation HUD (mode badge, timer, Claude step and results around the orb)"
install -m755 bin/dictation-status bin/dictation-cancel "$BIN/"
install -Dm644 share/dictation-hud/shell.qml \
    "${XDG_DATA_HOME:-$HOME/.local/share}/agent-kit/dictation-hud/shell.qml"
install -m644 systemd/dictation-hud.service "$HOME/.config/systemd/user/"
systemctl --user daemon-reload
systemctl --user enable dictation-hud.service
systemctl --user restart dictation-hud.service

step "Model: $MODEL (~1.6 GB, verified by Voxtype)"
"$BIN/voxtype" setup --download --model "$MODEL" --no-post-install

step "ydotool daemon (user service)"
# Upstream ships a user unit; write one if this build doesn't. The daemon
# needs /dev/uinput, which logind grants the active desktop user (uaccess).
if ! systemctl --user cat ydotool.service >/dev/null 2>&1; then
    mkdir -p "$HOME/.config/systemd/user"
    cat >"$HOME/.config/systemd/user/ydotool.service" <<'EOF'
[Unit]
Description=ydotool daemon (virtual input for Voxtype)
PartOf=graphical-session.target
After=graphical-session.target

[Service]
ExecStart=/usr/bin/ydotoold
Restart=on-failure

[Install]
WantedBy=graphical-session.target
EOF
    systemctl --user daemon-reload
fi
# At login the user manager starts a few ms before logind grants the uinput
# ACL, so ydotoold's first start failed with EACCES (and Restart= hid it).
# Wait up to 10 s for the device to become writable instead.
mkdir -p "$HOME/.config/systemd/user/ydotool.service.d"
cat >"$HOME/.config/systemd/user/ydotool.service.d/wait-for-uinput.conf" <<'EOF'
[Service]
ExecStartPre=/bin/sh -c 'i=0; while [ ! -w /dev/uinput ] && [ $$i -lt 100 ]; do sleep 0.1; i=$$((i + 1)); done'
EOF
systemctl --user daemon-reload
systemctl --user enable --now ydotool.service

step "Voxtype daemon (user service)"
"$BIN/voxtype" setup systemd
systemctl --user daemon-reload
systemctl --user enable voxtype.service
systemctl --user restart voxtype.service

step "Claude profiles and shortcuts"
install -m755 bin/dictation-agent bin/dictation-clean "$BIN/"
bind() {   # bind <key> <desktop id> <name>
    sed -e "s|@BIN@|$BIN|" -e "s|@CACHE@|${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit|" \
        "applications/$2" >"$HOME/.local/share/applications/$2"
    # KDE must know the launcher before the key is pressed, or kglobalaccel
    # fails to start it and drops the binding.
    kbuildsycoca6 >/dev/null 2>&1 || true
    "$BIN/agent-shortcut" "$1" "$2" "$3"
}
bind "$SHORTCUT" dictation-toggle.desktop "Dictation"
bind "$CLEAN_SHORTCUT" dictation-clean.desktop "Dictation: cleaned up"
bind "$AGENT_SHORTCUT" dictation-agent.desktop "Dictation: ask Claude"
bind "$CANCEL_SHORTCUT" dictation-cancel.desktop "Dictation: cancel"
bind "$REMIND_SHORTCUT" dictation-remind.desktop "Dictation: reminder"
mkdir -p "${XDG_CACHE_HOME:-$HOME/.cache}/agent-kit"
[ -x "$BIN/remind" ] || echo "Note: run ./install.sh too; Meta+N needs its remind command."

cat <<EOF

Done. Click into a text field, press $SHORTCUT, speak, press $SHORTCUT again.
A beep and the overlay mean the mic is live. End with "submit" to press Enter.

  $CLEAN_SHORTCUT   same, tidied by Claude Haiku before typing
  $AGENT_SHORTCUT   speak a prompt; a Claude Code window opens with it
  $CANCEL_SHORTCUT  throw the current recording away
  $REMIND_SHORTCUT        speak a reminder: "in 20 minutes check the oven"

  Status:   voxtype status        Logs: journalctl --user -u voxtype -f
  Config:   $conf
EOF
