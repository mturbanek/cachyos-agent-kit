---
name: diagnose-crash
description: Diagnose a crashed process from its systemd-coredump record or a Firefox crash dump. Use when given a PID or .dmp path from a crash notification or `coredumpctl list`, or when the user asks why a program crashed.
argument-hint: <pid> | <firefox .dmp path>
---

# Diagnose a crash

Argument (`$ARGUMENTS`): the PID of the crashed process, or the path to a Firefox `.dmp` file (the path may contain spaces). If none was given, use the newest entry in `coredumpctl list --no-pager`.

Work read-only. Do not change system state, restart services, or install packages without asking.

## Firefox crash dumps

If the argument is a `.dmp` path, follow these steps instead of the coredump steps below:

1. **Record**: run `firefox-crash-info "<path>"`. Do not read the `.extra` file directly: it holds the page URL, telemetry IDs and add-on list, and the helper prints only safe fields. Do not submit the crash report, or move or delete the dump.
2. **Who caused it**: check the `Source` line. "ANOTHER process" means something killed Firefox, so it isn't a bug inside Firefox itself. A SIGABRT with `kwin_killer_helper` in the journal at that moment points to KWin's "Not Responding → Terminate" dialog, so ask why Firefox hung. Look for the sender's PID with `journalctl _PID=<pid>`, though it may have logged nothing.
3. **Context**: same as step 3 below, around the printed time. Include wakes and repeated `NVRM` lines.
4. **Versions**: `pacman -Qi firefox`, plus any recent graphics driver or Mesa updates in `/var/log/pacman.log`.
5. **History**: list `*.dmp` files with dates in `~/.config/mozilla/firefox/Crash Reports/pending/` and `~/.config/mozilla/firefox/*/minidumps/` (older installs use `~/.mozilla/firefox/`).

The stack has no function names, only library plus offset, so name the library and don't guess the function. Then write the report below.

## Coredump steps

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
