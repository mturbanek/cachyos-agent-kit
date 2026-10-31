# cachyos-agent-kit

Omarchy-style AI agent integration for CachyOS / KDE Plasma, built around Claude Code.

- **One-key agent:** `Meta+`` opens Claude Code in its own terminal window, in `~/work`, in auto permission mode.
- **Crash handoff:** when one of your processes dumps core, a notification offers **Diagnose**, which opens Claude Code on the crash with the `diagnose-crash` skill.
- **System skill:** `~/.claude/skills/cachyos-system` tells the agent how *your* machine is set up and the rules for changing it.
- **fish abbreviations:** `cx` (claude, auto mode), `cxc` (continue last session), `cxa` (new agent window).

## Install

```sh
./install.sh                          # binds Meta+`
AGENT_SHORTCUT='Meta+Ctrl+A' ./install.sh   # or another key
```

No root needed. The installer:
- puts the scripts in `~/.local/bin`, the desktop entry in `~/.local/share/applications`, and abbreviations in `~/.config/fish/conf.d`
- installs the skills to `~/.claude/skills`, symlinked into `~/.agents/skills`
- enables the `crash-watch` user service
- binds the shortcut through kglobalaccel over D-Bus. Any action that already uses the key loses only that key; for example, KWin's "Walk Through Windows of Current Application" keeps `Alt+``.

Requires: claude, kitty (or set `AGENT_TERMINAL`), jq, libnotify ≥ 0.8 (`notify-send --action`), python-dbus, systemd-coredump.

Then edit `~/.claude/skills/cachyos-system/SKILL.md` to describe your machine. The installer never overwrites it.

## Configuration

| Variable | Default | Used by |
|---|---|---|
| `AGENT_WORKDIR` | `~/work` | agent-launch |
| `AGENT_TERMINAL` | `kitty` | agent-launch (must accept `--class`/`--title`) |
| `AGENT_PERMISSION_MODE` | `auto` | agent-launch |
| `AGENT_SHORTCUT` | ``Meta+` `` | install.sh |

## Crash notifications

- Only crashes of your own UID are shown. The same program notifies at most once a minute.
- `crash-mute <comm>` mutes a program, `crash-mute <comm> off` unmutes it, and `crash-mute` lists muted programs. `<comm>` is the COMM name from `coredumpctl list`.
- To diagnose by hand: `agent-launch "/diagnose-crash <pid>"`, or run `/diagnose-crash` inside Claude Code.
- To turn notifications off: `systemctl --user disable --now crash-watch`.

## Uninstall

```sh
systemctl --user disable --now crash-watch
rm ~/.local/bin/{agent-launch,crash-watch,crash-mute,agent-shortcut} \
   ~/.local/share/applications/claude-agent.desktop ~/.config/fish/conf.d/agent.fish \
   ~/.config/systemd/user/crash-watch.service ~/.agents/skills/{diagnose-crash,cachyos-system}
rm -r ~/.claude/skills/diagnose-crash
```

To free the shortcut, remove it in System Settings → Keyboard → Shortcuts → Claude Code.
