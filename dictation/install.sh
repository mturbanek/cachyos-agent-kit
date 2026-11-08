#!/bin/bash
# Local voice dictation for KDE Plasma: Voxtype (Whisper large-v3-turbo on the
# GPU through Vulkan), toggled with a global shortcut, typing through ydotool.
#
# usage: dictation/install.sh            (DICTATION_SHORTCUT=Meta+Z by default)
#
# Asks for sudo once, to install ydotool and wl-clipboard from the repos.
# Everything else goes in your home directory: the verified Voxtype binary in
# ~/.local/bin, its config, the model (~1.6 GB), and two user services.

set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=1.1.1
VARIANT=linux-x86_64-vulkan
# Voxtype's CI release-signing key. The AUR voxtype-bin package pins the same
# fingerprint, so the two sources vouch for each other.
FINGERPRINT=9CCF7915B750CAE8B095ED1AA3FC9F33FD209279
MODEL=large-v3-turbo
SHORTCUT=${DICTATION_SHORTCUT:-Meta+Z}
BIN=$HOME/.local/bin
URL=https://github.com/peteonrails/voxtype/releases/download/v$VERSION

step() { printf '\n\e[1;32m==> %s\e[0m\n' "$*"; }

for dep in curl gpg sha256sum systemctl python3; do
    command -v "$dep" >/dev/null || { echo "missing dependency: $dep" >&2; exit 1; }
done
[ -x "$BIN/agent-shortcut" ] || { echo "Run ./install.sh first (agent-kit provides agent-shortcut)." >&2; exit 1; }

step "Packages: ydotool (typing), wl-clipboard (fallback)"
missing=()
for p in ydotool wl-clipboard; do pacman -Q "$p" >/dev/null 2>&1 || missing+=("$p"); done
if (( ${#missing[@]} )); then
    sudo pacman -S --needed "${missing[@]}"
else
    echo "already installed"
fi

step "Voxtype $VERSION ($VARIANT): download and verify"
current=$("$BIN/voxtype" --version 2>/dev/null | grep -oE '[0-9]+\.[0-9]+\.[0-9]+' || true)
if [ "$current" = "$VERSION" ]; then
    echo "already installed"
else
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    file=voxtype-$VERSION-$VARIANT
    for f in "$file" "$file.asc" SHA256SUMS.txt SHA256SUMS.txt.asc; do
        curl -fsSL --proto '=https' -o "$tmp/$f" "$URL/$f"
    done
    export GNUPGHOME=$tmp/gnupg
    mkdir -m700 "$GNUPGHOME"
    gpg -q --keyserver hkps://keys.openpgp.org --recv-keys "$FINGERPRINT"
    gpg -q --verify "$tmp/SHA256SUMS.txt.asc" "$tmp/SHA256SUMS.txt"
    gpg -q --verify "$tmp/$file.asc" "$tmp/$file"
    (cd "$tmp" && grep -E "  $file\$" SHA256SUMS.txt | sha256sum -c --quiet -)
    echo "signature and checksum OK"
    unset GNUPGHOME
    install -Dm755 "$tmp/$file" "$BIN/voxtype"
fi
"$BIN/voxtype" --version

step "Config"
conf=${XDG_CONFIG_HOME:-$HOME/.config}/voxtype/config.toml
if [ -e "$conf" ]; then
    echo "keeping your $conf (template: dictation/config.toml)"
else
    install -Dm644 dictation/config.toml "$conf"
    echo "wrote $conf"
fi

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
systemctl --user enable --now ydotool.service

step "Voxtype daemon (user service)"
"$BIN/voxtype" setup systemd
systemctl --user daemon-reload
systemctl --user enable voxtype.service
systemctl --user restart voxtype.service

step "Shortcut: $SHORTCUT"
sed "s|@BIN@|$BIN|" applications/dictation-toggle.desktop \
    >"$HOME/.local/share/applications/dictation-toggle.desktop"
"$BIN/agent-shortcut" "$SHORTCUT" dictation-toggle.desktop "Dictation"

cat <<EOF

Done. Click into a text field, press $SHORTCUT, speak, press $SHORTCUT again.
A beep and a "Recording" notification mean the mic is live.

  Status:   voxtype status        Logs: journalctl --user -u voxtype -f
  Config:   $conf
EOF
