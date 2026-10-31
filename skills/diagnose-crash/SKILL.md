---
name: diagnose-crash
description: Diagnose a crashed process from its systemd-coredump record. Use when given a PID from a crash notification or `coredumpctl list`, or when the user asks why a program crashed.
argument-hint: <pid>
---

# Diagnose a crash

Argument: the PID of the crashed process (`$ARGUMENTS`). If none was given, use the newest entry in `coredumpctl list --no-pager`.

Work read-only. Do not change system state, restart services, or install packages without asking.

## Steps

1. **Record**: `coredumpctl info --no-pager <pid>` gives the executable, signal, command line, timestamp, whether the core is still stored, and a stack trace if one could be symbolized.
2. **Backtrace**: when the core is present and the trace in step 1 is thin, run
   `coredumpctl debug <pid> --debugger-arguments="-batch -ex 'thread apply all bt'"`.
   Debuginfod may download symbols. If it is slow or unavailable, use the trace you already have.
3. **Context**: run `journalctl --no-pager -b --since "<crash time - 2min>" --until "<crash time + 30s>"` and look for GPU errors (NVRM Xid, nvidia_drm), OOM kills, suspend/resume around the crash, and the program's own errors.
4. **Versions**: `pacman -Qo <exe>` then `pacman -Qi <pkg>` for the version and install date. Check whether the package or a library in the top frames (`pacman -Qo` on the .so) was updated recently: `grep -E '\] (upgraded|installed)' /var/log/pacman.log | tail -40`.
5. **History**: `coredumpctl list --no-pager <exe-name>` shows whether this is a one-off or a repeat, and whether repeats follow resume, a launch, or a quit.

## Report

Give a short report:
- **What crashed**: program, signal, and when (e.g. "47s after resume", "on quit").
- **Where**: the top meaningful frames and which library they belong to.
- **Likely cause**: give a confidence level and the evidence for it. Say plainly when the evidence is not enough.
- **Action**: one of: ignore (one-off or crash on exit), watch, mute (`crash-mute <comm>`), or a concrete fix or bug report with the details to include.

If the machine has a system skill (e.g. `cachyos-system`), check it for known benign noise and previous crash history before calling something new.
