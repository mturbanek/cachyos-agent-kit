---
name: review-update
description: Review a package update for problems before rebooting - failed initramfs or boot file builds, DKMS failures, scriptlet errors, .pacnew files, packages needing rebuilds, reboot needs. Use when given an update-check report path from the "Update finished" notification, or when the user asks whether the last update went OK or is safe to reboot after.
argument-hint: [report.md]
---

# Review a package update

Argument (`$ARGUMENTS`): an update-check report in `~/.local/state/agent-kit/updates/`. If none was given, use the newest report there, or run `update-check --last` to make one.

The report has the findings at the top and the pacman.log section of the update in `## Log`. update-check is a grep, so treat its findings as leads: confirm each one against the log and the live system, and look for anything it missed.

Work read-only. Never run `sudo`, `pacman -S/-R/-U`, `pacdiff` merges or reboots yourself. If the user wants a fix, follow the system skill's rules (for cobalt, `cachyos-system`: write a script in `~/work` for them to run, and back up `/etc` files first).

## What to check

1. **Boot readiness**, the reason this exists. For every kernel in "Kernels updated":
   - the log shows `Building initramfs for <kernel>` followed by `Initcpio image generation successful`
   - with limine-mkinitcpio-hook, `Copied: ... -> /boot/<machine-id>/<kernel>/vmlinuz` and `Updated: /boot/limine.conf`
   - `/usr/lib/modules/<version>/` exists and has `vmlinuz`
   - DKMS modules built for the new kernel: `dkms status` (readable as a user)
   - for NVIDIA, the module package matches the kernel version: `pacman -Q | grep -E '^(linux|nvidia)'`

   `/boot` is root-only, so you can't list it. Say what the log proves and what it doesn't. If any of this fails, say plainly **don't reboot yet**, explain why (for example, an initramfs without `sd-encrypt` can't unlock LUKS), and give the fix. The bootable btrfs snapshots in the Limine menu are the fallback if a reboot goes wrong.
2. **Errors and warnings**: for each one, find the package and hook that produced it, and decide whether it matters. Check the system skill's list of known benign noise.
3. **.pacnew / .pacsave**: for each file, `diff -u <file> <file>.pacnew` if readable. Summarize what changed upstream versus the local edits, and recommend keep, take or merge. Many `/etc` files are root-only; then just describe what the file controls.
4. **Rebuilds**: for packages rebuild-detector listed, say which library changed and whether they will break before they are rebuilt.
5. **Reboot / restarts**: explain why a reboot is recommended (which packages). If no reboot is needed but long-running programs use a replaced library, name them.
6. **Orphans**: list them (`pacman -Qtdq`). Recommend removing only ones that are clearly leftovers, never base, firmware or kernel packages.

## Report

Lead with a one-line verdict: **Safe to reboot**, **Fine, no reboot needed**, or **Don't reboot yet: <reason>**. Then the findings, most serious first, each with the evidence (log line or command output) and the action. Keep anything harmless to one line.

## Teaching it what's harmless

If a warning is harmless and will recur, offer to add a regex for it to `~/.config/agent-kit/update-noise` (one `grep -E` pattern per line, with a `#` comment saying why). Add it only when the user agrees, and keep patterns narrow so they can't hide real errors. Never add patterns that would match the boot checks (`ERROR`, `initramfs`, `dkms`, `vmlinuz`).
