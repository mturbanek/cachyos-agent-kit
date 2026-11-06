# cachyos-agent-kit

Omarchy-style AI agent integration for CachyOS / KDE Plasma, built around Claude Code.

- **One-key agent:** `Meta+`` opens Claude Code in its own terminal window, in `~/work`, in auto permission mode.
- **Crash handoff:** when one of your processes dumps core, a notification offers **Diagnose**, which opens Claude Code on the crash with the `diagnose-crash` skill.
- **System skill:** `~/.claude/skills/cachyos-system` tells the agent how *your* machine is set up and the rules for changing it.
- **Usage widget:** a panel widget showing your Claude plan's session (5-hour) and weekly limits, with reset countdowns, the Claude Code vs. chat split, and an "Open Claude Code" button.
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

Requires: claude, Plasma 6, kitty (or set `AGENT_TERMINAL`), jq, libnotify ≥ 0.8 (`notify-send --action`), python-dbus, systemd-coredump.

Then edit `~/.claude/skills/cachyos-system/SKILL.md` to describe your machine. The installer never overwrites it.

## Configuration

| Variable | Default | Used by |
|---|---|---|
| `AGENT_WORKDIR` | `~/work` | agent-launch |
| `AGENT_TERMINAL` | `kitty` | agent-launch (must accept `--class`/`--title`) |
| `AGENT_PERMISSION_MODE` | `auto` | agent-launch |
| `AGENT_SHORTCUT` | ``Meta+` `` | install.sh |

## Usage widget

After installing, right-click the panel → **Add Widgets…** → **Claude Usage**. The panel shows the session %. The icon turns amber at 75% and red at 90% of either limit. Click it for details; right-click for Open Claude Code / Refresh.

The data comes from `claude-usage`, which calls Anthropic's OAuth usage endpoint with Claude Code's own login (`~/.claude/.credentials.json`) at most every 2 minutes; the widget polls every 5. It **never refreshes the token**, because that rotates the stored login and could sign Claude Code out. If the login has expired, the widget shows the last numbers plus a note until you next use Claude Code. Run `claude-usage --force | jq` to see the raw summary.

This endpoint is undocumented and may change.

## Crash notifications

- Only crashes of your own UID are shown. The same program notifies at most once a minute.
- Firefox crashes are caught too. Firefox handles its own crashes, so they never reach systemd-coredump; `crash-watch` checks for new dumps every 10 seconds instead. A crash just before a reboot notifies after the next login. Mute these with `crash-mute firefox`. To summarize a dump by hand, without its URL and telemetry IDs: `firefox-crash-info <file.dmp>`.
- `crash-mute <comm>` mutes a program, `crash-mute <comm> off` unmutes it, and `crash-mute` lists muted programs. `<comm>` is the COMM name from `coredumpctl list`.
- To diagnose by hand: `agent-launch "/diagnose-crash <pid>"`, or run `/diagnose-crash` inside Claude Code.
- To turn notifications off: `systemctl --user disable --now crash-watch`.

## Uninstall

```sh
systemctl --user disable --now crash-watch
kpackagetool6 -t Plasma/Applet -r io.github.mturbanek.claudeusage
rm ~/.local/bin/{agent-launch,crash-watch,crash-mute,firefox-crash-info,agent-shortcut,claude-usage} \
   ~/.local/share/applications/claude-agent.desktop ~/.config/fish/conf.d/agent.fish \
   ~/.config/systemd/user/crash-watch.service ~/.agents/skills/{diagnose-crash,cachyos-system}
rm -r ~/.claude/skills/diagnose-crash
```

To free the shortcut, remove it in System Settings → Keyboard → Shortcuts → Claude Code.
