# Changelog

## 1.2.1 — 2026-11-07
- Claude Usage widget fits vertical panels: the icon stacks above the
  percentage, which shrinks to the panel width instead of overflowing it.

## 1.2.0 — 2026-11-05
- crash-watch now notifies about Firefox crashes, which never reach
  systemd-coredump, including a crash just before a reboot.
- New `firefox-crash-info` summarizes a dump without its URL or telemetry IDs.
- `/diagnose-crash` accepts a Firefox `.dmp` path as well as a PID.

## 1.1.0 — 2026-10-31
- Claude Usage panel widget (session + weekly limits, reset countdowns,
  usage split, Open Claude Code) backed by the new `claude-usage` script.

## 1.0.3 — 2026-10-31
- agent-launch run from a shell now detaches: the prompt comes back immediately
  and kitty log noise (e.g. "Unknown OSC escape code") stays out of your terminal.

## 1.0.2 — 2026-10-31
- Fix: Meta+` still did nothing on a real key press. agent-shortcut now registers
  with SetPresent, so kglobalaccel treats the action as active right away.

## 1.0.1 — 2026-10-31
- Fix: Meta+` did nothing. The Plasma session PATH has no ~/.local/bin, so the
  desktop entry now uses an absolute Exec path (written by install.sh).
- Desktop entry renamed to claude-agent.desktop.

## 1.0.0 — 2026-10-31
- agent-launch + Meta+` shortcut (agent-shortcut, kglobalaccel D-Bus)
- crash-watch user service, crash-mute, diagnose-crash skill
- cachyos-system skill template, fish abbreviations, install.sh
