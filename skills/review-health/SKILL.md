---
name: review-health
description: Review the weekly health-check report - failed units, crashes, suspends that never woke, launcher errors, disks, temperatures, SMART, updates, .pacnew files, backups - and say what actually needs doing. Use when given a health-check report path from the "Health check" notification, or when the user asks how the system has been doing this week.
argument-hint: [report.md]
---

# Review a weekly health check

Argument (`$ARGUMENTS`): a report in `~/.local/state/agent-kit/health/`. If none was given, use the newest one there, or run `health-check` to make one (it prints the path).

`health-check` is a collector, not a judge: it counts things. Treat each line under "Problems" and "Worth a look" as a lead. For each one, find the evidence and decide whether it matters.

Work read-only. Never run `sudo`, install or remove packages, or restart system services yourself. If something needs fixing, follow the system skill's rules (on cobalt, `cachyos-system`: a script in `~/work` for the user to run, with backups of anything in `/etc`).

## How to check each kind of finding

- **Unit failures**: `journalctl -u <unit>` (or `--user -u`) around each failure. Note when it happened (boot, login, suspend, resume, shutdown) and whether it recovered on its own (a restart that succeeded, or a later run that worked). Recovered and harmless is one line. Recurring and user-visible is a finding.
- **Crashes**: `coredumpctl list` / `coredumpctl info <pid>`. For a crash worth digging into, offer `/diagnose-crash <pid>` rather than doing the full diagnosis here. Crashes at shutdown or on quit are usually harmless.
- **Suspend never woke / unclean shutdown**: compare `journalctl --list-boots` with `last -x`. A boot that ends at "Performing sleep operation" with no "returned from sleep" is a hang during sleep or wake. Say what the logs can and can't show.
- **Launcher** (agent-kit's `agent-launcher.service`, when installed): warnings are grouped since the last launcher install, so each one comes from the code running now. Find the line in `~/.local/share/agent-kit/launcher/shell.qml` (the `@shell.qml[line:col]` in the message) and say what's broken for the user. High average CPU over a long run means a helper respawning or a busy timer: check `systemctl --user status agent-launcher` for child processes. A fix goes into the agent-kit repo, and `tests/launcher-smoke` should pass before it's installed.
- **Disks, temperatures, SMART**: confirm with `df -h`, `sensors`, `journalctl -u smartd`. SMART warnings always come first.
- **.pacnew files**: what each one controls, and whether a cleanup script already exists in `~/work`.
- **Backups**: if the last backup is old, check whether the NAS is mounted and Kup is still scheduled.

Check the system skill's list of known benign log noise before calling anything new.

## Report

Lead with a one-line verdict: **All good**, **A few small things**, or **Needs attention: <the main thing>**. Then the findings, most important first, each with the evidence and a concrete next step (or "nothing to do"). Group harmless items into one short line at the end.

## Teaching it what's harmless

If a finding is harmless and will recur every week, offer to add a pattern to `~/.config/agent-kit/health-noise` (one `grep -E` pattern per line, with a `#` comment saying why). Add it only when the user agrees, and keep patterns narrow (match the unit name, not a whole result type). It is then listed as known noise and no longer counts toward the notification.
