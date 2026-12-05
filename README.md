# cachyos-agent-kit

A set of small tools that make Claude Code feel like part of a KDE Plasma desktop instead of something you open in a terminal. One key brings up an agent, a keyboard-first launcher handles apps, files, math and quick questions, and the system watches for crashes, bad updates and slow weeks, then offers to hand the problem straight to Claude. It's written for CachyOS on Plasma 6, but most of it works on any Arch-based Plasma setup.

Here's what's in it:

- **One-key agent:** `Meta+`` brings up your Claude Code window (or opens one, in `~/work`, in auto permission mode); press it again to tuck it away. `Meta+Alt+`` always opens a new one.
- **Launcher:** `Meta+Space` opens a keyboard-first, frosted-glass launcher: apps ranked by match and how often you use them, inline math, `?` for quick Claude answers right in the launcher, `=` for qalc conversions, `>` to run a command, `:` for emoji, `w` to switch windows, Steam and Faugus games right in the app search, `c` to resume a Claude Code session, home controls, and lock/sleep/restart/shut down/log out.
- **Ask about anything:** `Meta+Ctrl+`` asks Claude about what's on your clipboard (text or an image); Dolphin's right-click menu gets **Ask Claude about this** for files and folders.
- **Reminders:** `remind 25 check the oven`, `remind tomorrow at 9 renew the domain`.
- **Copy text from screen:** `Meta+Shift+T`, drag a box, and its text (OCR) is on your clipboard, with **Ask Claude** one click away.
- **Update check:** after every pacman transaction, checks that each updated kernel got its initramfs and boot files, and looks for scriptlet errors, `.pacnew` files and pending rebuilds. If anything needs a look, a notification offers **Review with Claude**. Idle sleep is held off while pacman runs.
- **Voice input (optional):** `voice/install.sh` adds speech to the launcher with Voxtype (Whisper on the GPU, fully local): press `Alt+Z` in Meta+Space and say "open Firefox", "ask Claude why …" or "what's 12 times 3".
- **Lighting cues (optional):** with OpenRGB, `rgb/install.sh` makes your keyboard and case react: amber while a reminder waits, a soft accent pulse when a long Claude turn finishes, a rainbow sweep after a clean update, a ripple when the launcher opens something.
- **Weekly health check:** every Sunday, a one-line verdict on the past week (failed units, crashes, suspends that never woke, launcher errors, disks, temperatures, SMART, updates, `.pacnew` files, backups), with **Review with Claude**.
- **Crash handoff:** when one of your processes dumps core, a notification offers **Diagnose**, which opens Claude Code on the crash with the `diagnose-crash` skill.
- **System skill:** `~/.claude/skills/cachyos-system` tells the agent how *your* machine is set up and the rules for changing it.
- **Usage widget:** a panel widget showing your Claude plan's session (5-hour) and weekly limits, with reset countdowns, the Claude Code vs. chat split, and an "Open Claude Code" button.
- **Slant Alt+Tab switcher:** floating slanted glass tiles of your windows that fall into place from the top of the screen, each at its own speed and tilt; the selected window glows in your accent color and the row leans as it slides. Pick it in System Settings → Task Switcher.
- **OLED screensaver (opt-in):** after 3 minutes idle, slow aurora curtains on black with a dim clock that wanders, colored by time of day (your accent by day). Stays away during video and games; any key, click or mouse movement dismisses it.
- **Tiling (opt-in):** `kde-tiling install` turns Plasma into a keyboard-driven tiling desktop with Polonium: `Meta+1…5` desktops, `Meta+arrows` focus, `Meta+Return` terminal, `Meta+W` close. `kde-tiling restore` undoes all of it.
- **fish abbreviations:** `cx` (claude, auto mode), `cxc` (continue last session), `cxa` (new agent window).

## How it's built

There's no daemon framework or build step: each feature is a small script or QML file wired into the desktop with systemd user units, KDE global shortcuts and D-Bus.

- **QML (Qt 6 / Qt Quick)** for everything you see. The launcher and screensaver run on [Quickshell](https://quickshell.org) (Wayland layer-shell windows, `Quickshell.Io` for talking to helper processes) and lean on `QtQuick.Shapes` for the slanted card, `QtQuick.Effects` (MultiEffect) for blur, glow and masks, and `QtMultimedia` for sound. The usage widget is a Plasma 6 plasmoid built with Kirigami and Plasma components, and the Slant switcher is a KWin tabbox script.
- **Python 3** for the helpers that need real logic: the launcher's back ends (file previews, Claude session list, games, emoji), the usage widget's data, shortcut binding, `kde-tiling`, Firefox crash dumps and the lighting cues. It sticks to the standard library plus `dbus-python` for D-Bus calls (kglobalaccel, KWin). The OpenRGB client is a small hand-written implementation of the OpenRGB SDK protocol (`bin/openrgb_sdk.py`), so no extra package is needed. The launcher's sound effects were synthesized once with NumPy; that script isn't needed to run anything.
- **Bash** for the glue and the watchers: the installer, launching and focusing the agent window, clipboard and OCR handoffs, reminders, crash watching, and the update and health checks.
- **systemd user units** tie it together: services for the launcher, crash watcher and lighting cues, timers for the health check and each reminder, and a path unit that notices when pacman takes its lock so the update check can run afterwards.

Command-line tools it calls along the way: `claude` (Claude Code), `kitty`, `jq`, `notify-send`, `qdbus6`/`busctl`, `kstart`, `wl-clipboard`, `qalc` (conversions), `fd` (file search), `sqlite3` (app usage history), `spectacle` + `tesseract` (OCR), and `ffmpegthumbnailer`/`pdftoppm` (previews). Optional pieces bring their own: [Voxtype](https://github.com/peteonrails/voxtype) for voice, [OpenRGB](https://openrgb.org) for lighting, [Polonium](https://github.com/zeroxoneafour/polonium) for tiling.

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

Optional: wl-clipboard, so Ask Claude can take clipboard images (text works without it, through Klipper).

Requires: claude, Plasma 6, kitty (or set `AGENT_TERMINAL`), jq, libnotify ≥ 0.8 (`notify-send --action`), python-dbus, systemd-coredump.

Then edit `~/.claude/skills/cachyos-system/SKILL.md` to describe your machine. The installer never overwrites it.

## Configuration

| Variable | Default | Used by |
|---|---|---|
| `AGENT_WORKDIR` | `~/work` | agent-launch |
| `AGENT_TERMINAL` | `kitty` | agent-launch (must accept `--class`/`--title`) |
| `AGENT_PERMISSION_MODE` | `auto` | agent-launch |
| `AGENT_SHORTCUT` | ``Meta+` `` | install.sh (focus or open) |
| `AGENT_NEW_SHORTCUT` | ``Meta+Alt+` `` | install.sh (always a new window) |
| `AGENT_ASK_SHORTCUT` | ``Meta+Ctrl+` `` | install.sh |
| `OCR_SHORTCUT` | `Meta+Shift+T` | install.sh |
| `LAUNCHER_SHORTCUT` | `Meta+Space` | install.sh (launcher; needs Quickshell) |
| `OCR_LANGS` | `eng` | ocr-region (e.g. `eng+deu`; needs `tesseract-data-<lang>`) |

## Usage widget

After installing, right-click the panel → **Add Widgets…** → **Claude Usage**. The panel shows the session %. The icon turns amber at 75% and red at 90% of either limit. Click it for details; right-click for Open Claude Code / Refresh.

The data comes from `claude-usage`, which calls Anthropic's OAuth usage endpoint with Claude Code's own login (`~/.claude/.credentials.json`) at most every 2 minutes; the widget polls every 5. It **never refreshes the token**, because that rotates the stored login and could sign Claude Code out. If the login has expired, the widget shows the last numbers plus a note until you next use Claude Code. Run `claude-usage --force | jq` to see the raw summary.

This endpoint is undocumented and may change.

## Launcher

![The launcher sliding through its modes: apps, run, windows, Claude sessions, ask Claude, calculate, emoji](docs/launcher-demo.gif)

`Meta+Space` opens it; `Esc`, the key again, or a click outside closes it. Type to search:

| Type | Does |
|---|---|
| `fire`, `ffx`, `lc` | apps, by name, word starts, initials or letters within a word, with the matched letters highlighted; ranked by match plus how often you've launched them lately |
| `2+2*3` | arithmetic is answered as the first row; Enter copies it |
| `= 3 ft to cm` | qalc: units, currencies, functions |
| `? how many ml in a cup` | `Enter` streams a short answer into the launcher; `Enter` again copies it, `Shift+Enter` continues in Claude Code |
| `> htop` | runs a command in kitty; below it, the last 50 commands you've run from here, newest first; with the box empty nothing is selected until you press `Down`, and `Shift+Enter` on one puts it in the box to edit |
| `sleep`, `lock`, `restart`… | system actions (restart, shut down and log out ask first) |
| `:` or `: party` | emoji by name or keyword (Plasma's emoji list); `Enter` copies it; the ones you use float to the top |
| `w ` or `w fire` | open windows, by title or app (KWin's window list); `Enter` switches to it. Typing an app's name also lists its open windows (up to 2) below the app |
| `bald`, `battle` | installed games, ranked with the apps: Steam (every library; Proton and runtimes left out) and Faugus; `Enter` starts it |
| `c ` or `c launcher` | your 40 most recent Claude Code sessions, by name or first prompt, newest first; `Enter` resumes it in its folder. The peek drawer shows the selected session's last prompt and the start of Claude's reply |
| `tv off`, `tv on` | the TV, when [lgtv-sleep](https://github.com/mturbanek/lgtv-sleep) is installed |
| `lights purple`, `lights off`, `lights on` | case and keyboard lighting (needs the RGB add-on); also `lights #ff8800` and OpenRGB profile names |
| `nas` | opens `/mnt/nas` |
| `scr`, `down` | recent files and folders (KDE's history of what you opened in Dolphin, Gwenview, Spectacle…), up to 3 on a clear match; `Enter` opens, `Shift+Enter` shows a file in its folder |
| `readme`, `boat ins` | any file or folder under `~` by name (hidden, git-ignored, Wine-prefix and game-install paths left out), from 3 letters; up to 3, in a **Files** section below everything else so they never push an app off the top |
| `~/` or `/` | walks folders: the list is that folder, filtered by what you type after the last `/` (a leading `.` shows hidden ones); `Enter`, a click or `Tab` goes into the selected folder (`Tab` on a file fills in its name), `Shift+Tab`, `Backspace` right after a `/` or the mouse's Back button goes up, each move sliding like a mode switch; `Enter` opens a file, `Shift+Enter` opens a folder in Dolphin or shows a file there |
| *(any file or folder row)* | a **peek drawer** pulls out of the card's right edge (flush, at its slant, sized to what it shows): an image, a PDF's first page, a video frame, a text file's first lines or a folder's contents, with type, size and age underneath; click it to open (`bin/launcher-peek`; thumbnails cached in `~/.cache/agent-kit/peek`) |
| *(an app row, once you've typed or moved)* | the peek drawer lists the app's **recent files** (KDE's activity history and `recently-used.xbel`); `Tab` moves into the list, `↑`/`↓` pick, `Enter` opens the file in that app, `Esc` comes back; or click one |
| `firefox private`, `steam lib` | app actions (the extra entries in an app's menu: New Private Window, Library, Capture Region…), as "app action" or by the action's name; `Shift+Enter` on an app lists its actions under it |
| `sounds`, `mute` or `Ctrl+M` | **launcher sounds**: a soft chime opening and closing, and a whoosh panned the way the door slides on a mode or folder change. The row shows whether they're on; `Enter` (or `Ctrl+M` anywhere in the launcher) toggles them, remembered across restarts. They stay quiet by themselves while Plasma's Do Not Disturb is on. Sounds are synthesized by `share/launcher/sounds/make-sounds.py` |
| `Alt+Z` or the mic | speak instead of typing (with `voice/install.sh`) |

With the box empty it shows your 3 most-used apps, then every other app A–Z; the list scrolls with the mouse wheel or the keys. `Up`/`Down`, `Tab`, `Ctrl+J`/`K` or `Ctrl+N`/`P` select, `PageUp`/`PageDown` jump a screenful; `Enter` runs; a chip on the selected row says what it will do (Open, Switch, Run, Copy…), and the footer shows the other keys. A prefix (`?`, `=`, `>`, `:`, `w `, `c `) switches the mode without staying in the box: the chip, color and placeholder show the mode, and `Backspace` in an empty box goes back to apps. With the box empty, `Left`/`Right` step through the modes (apps → run → windows → sessions → ask → calc → emoji, wrapping around) as sliding doors, with dots in the footer showing where you are (click one to jump); once you've typed something they move the cursor as usual. In apps mode the footer's right end has Lock, Sleep, Shut down and Restart buttons; the last two ask for a second click within 3 s.

**Quick answers:** `? question` then `Enter` runs `claude -p` with Haiku (no tools, no MCP servers, no saved session) and streams a short, formatted answer into the card; the first words usually arrive in under a second. `Esc` stops it. Set `AGENT_LAUNCHER_MODEL` in the service's environment to use another model. It uses your Claude plan.

**Most used:** apps are ranked from KDE's launch history (the one Kickoff reads), counting each launch from the last 90 days at half weight per week of age. Launches from the launcher are recorded there too, so they count here and in Kickoff's frequently used.

**Lights:** `lights` (also usable from a terminal: `lights list`) sets every OpenRGB device to one color through the SDK server, for this session only. `lights on` loads OpenRGB's startup profile, and waking from sleep does the same.

**Voice:** press `Alt+Z` (or click the mic), speak, and press `Alt+Z` again. What you said lands in the search box; apart from clearly named apps (below), nothing runs until you press `Enter`. `Esc` cancels the recording. Phrases are mapped to the prefixes: "ask Claude …" or "hey Claude …" becomes `? …`; "what's 12 times 3", "convert 100 dollars in euros", or anything starting with a number becomes `= …` with spoken operators turned into symbols; "open Steam" (or just "Steam") **opens Steam right away**: a spoken app name runs without `Enter` when the match is clear. With "open", "launch" or "start" a word-start match is enough; a bare name has to match the start of one app's name with no close runner-up ("settings" waits for you to pick). Only apps are opened this way; system actions like sleep or shut down always wait for `Enter`. The name shows for a third of a second first, and pressing any key cancels. Type `?`, `=` or `>` first to put what you say straight into that mode. `agent-launcher voice` opens the launcher already listening; bind it in System Settings → Shortcuts if you want a key for that. Level bars replace the mic while you speak; a soft tone marks the mic opening and closing, and Plasma's completion sound plays when the transcript is in (`AGENT_LAUNCHER_SOUNDS=0` in the service's environment mutes the launcher's). It needs `voice/install.sh` (Voxtype, local Whisper).

It runs as `agent-launcher.service` (Quickshell) and stays loaded, so it opens in a frame; while hidden it sits under every window and takes no input. If the service is down, `Meta+Space` starts it. Needs `quickshell`; `libqalculate` for math and `sqlite` for usage ranking are optional. Colors follow your Plasma color scheme and accent color, live.

**Look:** a slanted glass card whose top edge catches the light, tinted by the mode you're in, on a soft shadow. Text is set in Inter when it's installed (`pacman -S inter-font`; Adwaita Sans, Geist or Fira Sans otherwise). `AGENT_LAUNCHER_STYLE=classic` in the service's environment brings back the pre-2.19 look; `qs -p ~/.local/share/agent-kit/launcher ipc call launcher style fresh|classic` flips it until the next restart. `AGENT_LAUNCHER_MOTION_SPEED` (e.g. `0.8`, `1.5`, or `plasma` for Plasma's animation speed) scales all of the launcher's motion.

**Testing changes:** `tests/launcher-smoke` runs this checkout's launcher and `bin/` in a throwaway Quickshell instance (sounds off) and drives it over IPC: it opens and stays open, finds an app, calculates, walks a folder, previews an image, a text file, a folder and an unreadable folder, survives a failing `launcher-peek`, closes, and leaves no QML warnings in its log. Its window shows for about 15 s. Run it before installing a launcher change; it needs `jq`.

## Alt+Tab switcher (Slant)

`./install.sh` installs **Slant**, a KWin task switcher in the launcher's style, but leaves your current one selected. Pick it in System Settings → Window Management → Task Switcher (or `kwriteconfig6 --file kwinrc --group TabBox --key LayoutName agent-kit-slant && qdbus6 org.kde.KWin /KWin reconfigure`).

- Each window is a floating glass tile cut to the launcher's lean, with its live thumbnail and app icon. The selected one sits in the middle at full size with a rim and glow in your Plasma accent color (it follows the wallpaper accent when that's on); neighbours shrink and darken, and the ends fade out.
- Opening, the tiles fall in from above the top of the screen, the selected one first, each at its own speed and tilted its own way, and straighten as they land; then a shine sweeps across the selected tile. The whole entrance takes about 0.7 s, and `Tab` or releasing `Alt` works during it.
- `Tab`/`Shift+Tab` (and `←`/`→`) slide the row; the tiles lean into the motion and spring back upright when it stops. The window title sits on a small chip under the selected tile. Click a tile to switch to it.

It runs inside KWin, so it sticks to QtQuick (no sounds). KWin caches a switcher's QML until KWin restarts, so after updating it, log out and back in to see the change; to try edits right away, install a copy under a new `Id` and select that.

## Screensaver (opt-in)

An OLED-friendly screensaver: slow aurora curtains on black (most of the screen stays off, and nothing stays lit in one place) with a dim 12-hour clock that wanders across the screen over several minutes. Night is deep indigo and teal and dimmer, dawn rose and amber, day your Plasma accent, dusk magenta and orange. It runs as `agent-screensaver.service` (Quickshell, `share/screensaver/`); the aurora is a shader drawn at a third of the resolution, 24 times a second (about 13% of one core and 10 W of GPU while it shows, nothing while it doesn't).

- Shows after 3 minutes without input (`AGENT_SCREENSAVER_IDLE=<seconds>` in the service's environment to change it).
- Stays away while something asks to keep the screen on: video players and fullscreen browsers (Wayland idle inhibitors), and games and players that ask Plasma (`org.freedesktop.ScreenSaver`, checked through PowerDevil). Not shown while the screen is locked.
- Any key, click or mouse movement dismisses it. The key that wakes it is swallowed, so it doesn't land in the window underneath.

`./install.sh` installs it but doesn't turn it on, because it only makes sense with Plasma's timings changed: Plasma's lock screen covers everything, so by default it would take over at 5 minutes. To turn it on:

```sh
systemctl --user enable --now agent-screensaver.service
# no dimming, lock when the screen turns off (10 min), sleep unchanged
kwriteconfig6 --file powerdevilrc --group AC --group Display --key DimDisplayWhenIdle false
kwriteconfig6 --file powerdevilrc --group AC --group Display --key LockBeforeTurnOffDisplay true
kwriteconfig6 --file kscreenlockerrc --group Daemon --key Timeout 10
qdbus6 org.kde.Solid.PowerManagement /org/kde/Solid/PowerManagement reparseConfiguration
```

That gives: screensaver from 3 minutes, screen off and lock at 10, sleep at 15 (Plasma's default). The machine stays unlocked 5 minutes longer than Plasma's default while idle. Try it right away with `qs -p ~/.local/share/agent-kit/screensaver ipc call screensaver start` (`stop` to end it). Quickshell caches the shader: restart the service after changing `aurora.frag` (install.sh does).

## Tiling (opt-in)

`./install.sh` puts `kde-tiling` in `~/.local/bin` but doesn't run it, because it rebinds a lot of keys. Run `kde-tiling install` to:

- install [Polonium](https://github.com/zeroxoneafour/polonium) 1.2.2 (the download is checked against the release's SHA-256) and turn it on: binary-tree (dwindle) layout, no titlebars, and Steam, Faugus, Battle.net and OpenRGB left floating (edit `POLONIUM_CONF` to change these)
- make 5 virtual desktops, with 10 px gaps and inactive windows dimmed
- bind these keys live, with no relogin:

| Keys | Does |
|---|---|
| `Meta+1…5` / `Meta+Shift+1…5` | switch to / move window to desktop |
| `Meta+Tab` / `Meta+Shift+Tab` | next / previous desktop |
| `Meta+arrows` | focus the tile in that direction |
| `Meta+Shift+arrows` | move the window |
| `Meta+Ctrl+arrows` | resize |
| `Meta+T` or `Meta+Shift+Space` | tile / float the window |
| `Meta+W`, `Meta+F`, `Meta+O` | close, fullscreen, overview |
| `Meta+Return`, `Meta+B`, `Meta+E` | kitty, Firefox, Dolphin (skipped if not installed) |
| `Meta+\` / `Meta+|` | Polonium settings / cycle layout engine |

Keys are added to an action's existing ones (Desktop 1 keeps `Ctrl+F1`); any other action that had a key loses only that key. On a default Plasma 6 that means quick tiling (`Meta+arrows`), task-manager entries (`Meta+1…5`), window walking (`Meta+Tab`, `Meta+Shift+Tab`), Overview (`Meta+W`), window to screen (`Meta+Shift+Left`/`Right`), desktop switching (`Meta+Ctrl+arrows`), Edit Tiles (`Meta+T`) and the power profile (`Meta+B`). Shifted digits assume a US-style layout.

Before changing anything, it saves `kwinrc`, `kglobalshortcutsrc` and every key and setting it touches to `~/.local/state/agent-kit/backups/kde-tiling/`, updating that record as it goes, so `kde-tiling restore` can put everything back even after a failed run. Running `install` again is safe and keeps the original record. `kde-tiling status` lists the keys.

## Ask Claude

`Meta+Ctrl+`` opens a terminal that previews your clipboard and asks for a question. Press Enter on an empty line for "Explain this." The window then becomes the Claude session. Long text (over 4000 characters) and images go to `~/.cache/agent-kit/ask/` and Claude is given the path. The last 20 are kept.

In Dolphin, right-click files or folders → **Ask Claude about this**. From a shell: `agent-ask` or `agent-ask --files <paths>`.

The preview shows exactly what will be sent, so check it before you ask if you might have copied a password.

## Reminders

```sh
remind 25 check the oven              # in 25 minutes
remind 1h30m stretch                  # also 90s, 2h
remind 14:30 call the dentist         # today, or tomorrow if 14:30 has passed
remind friday at 3pm send the invoice # anything else is read by Claude Haiku
remind friday check for updates       # a day alone means 9:00 (REMIND_DEFAULT_TIME)
remind list
remind cancel <id|all>
```

Anything `remind` can't parse itself ("tomorrow at 9", "friday", "end of the month") goes to Claude Haiku to read the time: a day alone means 9:00 that day, "this weekend" means Saturday, "next week" means Monday, and "later" means about three hours from now.

The reminder pops up as a notification that stays on screen, with **Snooze 10 min** and **Done**. Each reminder is a systemd user timer on the wall clock, so one that comes due while the PC is asleep fires right after it wakes. Reminders don't survive a reboot or logout.

## Copy text from screen

`Meta+Shift+T` opens Spectacle's region selector. Drag a box (Esc cancels) and the text in it goes to the clipboard. A notification shows the first lines, with **Ask Claude** to open `agent-ask` on it. `ocr-region --stdout` prints the text instead.

Before OCR, the image is converted to grayscale, inverted if it's light text on dark (tesseract reads dark text on light much better), and doubled in size if the selection is small. Spacing is preserved, so columns and code keep their alignment. Needs `tesseract`, `tesseract-data-eng` and `wl-clipboard`; the image prep uses `python-pillow` if it's installed.

## Update check

`update-watch.path` notices when pacman takes its lock, however the update was started (arch-update, pacman, paru, Octopi). While pacman runs, Plasma won't idle the machine to sleep. Choosing Sleep yourself still works, because logind won't let a user service block that without a password. When pacman finishes, `update-check` reads that update's section of `/var/log/pacman.log` and writes a report to `~/.local/state/agent-kit/updates/`:

- **Problems** (critical notification): an initramfs build that didn't report success, an updated kernel that wasn't copied to `/boot` (limine-mkinitcpio-hook), or error lines from scriptlets and hooks such as DKMS. The notification says not to reboot.
- **Needs a look**: unexpected warnings, new `.pacnew`/`.pacsave` files, packages rebuild-detector flags, root filesystem over 90% full.
- **Info**: reboot recommended (only if it hasn't happened since), orphaned packages.

A clean update that upgraded something gets a low-priority notification. A clean install of new packages gets none. **Review with Claude** runs `/review-update`, which checks the findings against the log and the live system, says whether it's safe to reboot, and helps merge `.pacnew` files. It never runs sudo itself.

- Re-check the last update: `update-check --last`
- Hide a harmless message: add a regex to `~/.config/agent-kit/update-noise`. `/review-update` offers to do this.
- Run your own steps afterwards: executables in `~/.config/agent-kit/hooks/post-update.d/` are run with the report path, with `UPDATE_STATUS` set to `ok`, `attention` or `problem`.
- History: `journalctl --user -u update-watch`
- Turn off: `systemctl --user disable --now update-watch.path`

`/boot` is root-only, so the boot check relies on what the hooks logged rather than inspecting the files.

## Weekly health check

`health-check.timer` runs `health-check --notify` on Sundays at 10:00 (or soon after, if the PC was off). It reads the past week without root and writes a report to `~/.local/state/agent-kit/health/`:

- **Problems**: units failed right now, a suspend that never woke, an unclean shutdown, a disk over 90%, anything at 90 °C or more, SMART warnings, the launcher averaging over 5% CPU in its current run (a runaway loop).
- **Worth a look**: units that failed during the week (grouped, with counts), core dumps and Firefox crash dumps, a disk over 80%, `.pacnew`/`.pacsave` files, two weeks without updates while some are pending, no Kup backup for 48 hours, launcher QML warnings and errors since its last install (grouped), a finished launcher run of 10+ minutes that averaged over 5% CPU.
- **Context**: suspends that all woke, the last update, the last backup, orphans, grouped kernel errors.

The notification gives the count and the top three; **Review with Claude** runs `/review-health`, which checks each lead against the logs and says what actually needs doing.

- Run it now: `health-check` (prints the summary and report path), or `health-check --days 30`
- Hide recurring harmless findings: add a regex to `~/.config/agent-kit/health-noise`. `/review-health` offers to do this.
- Turn off: `systemctl --user disable --now health-check.timer`

## Voice input (optional)

```sh
voice/install.sh        # run ./install.sh first; safe to re-run
```

Adds speech to the launcher: in Meta+Space press `Alt+Z` (or click the mic), speak, and press `Alt+Z` again. See [Launcher](#launcher) for what you can say. Everything runs locally.

What the installer does:
- Downloads Voxtype's Vulkan build and checks its GPG signature against the release-signing fingerprint (the same one the AUR package pins) and its SHA-256 before installing it to `~/.local/bin`.
- Writes `~/.config/voxtype/config.toml` (upgrading its own older versions, with a backup in `~/.local/state/agent-kit/backups/`) and downloads whisper `large-v3-turbo` (~1.6 GB).
- Enables the `voxtype` user service. Voxtype runs headless: no overlay, no hotkeys, nothing typed. The launcher starts and stops recordings and reads the transcript from a file.
- Enables `voxtype-watchdog.timer`: once a minute it checks Voxtype's log for an audio-stream error loop and restarts it if it's stuck (at most 3 times in 30 minutes; after that the unit fails so the health check reports it). Voxtype 1.1.1 can get stuck after its output device disappears and comes back, for example an HDMI TV switched off while the PC sleeps: it never reopens the stream, logs the same `POLLERR` error hundreds of thousands of times a second (CPU in voxtype and journald, older journal entries rotated away) and never exits.
- Upgrading from the old dictation add-on removes its hotkeys (`Meta+Z` family, `Meta+N`), its overlays (Voxtype's orb and the HUD) and their helper scripts.

- **Silence is dropped:** a recording with no speech is discarded instead of letting Whisper invent text.
- **Word fixes:** add words Whisper keeps getting wrong to `replacements` under `[text]` in the config.
- **VRAM:** the model stays loaded on the GPU (~1.6 GB) so answers come back right away. To free it between uses, set `on_demand_loading = true` under `[whisper]`; each recording then waits for the model to load.

Status: `voxtype status`. Logs: `journalctl --user -u voxtype -f`. Watchdog restarts: `journalctl --user -u voxtype-watchdog`.

## Lighting cues (optional)

```sh
rgb/install.sh        # no root; safe to re-run
```

| When | Lights |
|---|---|
| A reminder is on screen | keyboard and case breathe amber until you click it |
| A Claude Code turn of 45 s or more finishes | two soft pulses in your Plasma accent color |
| An update finished | clean: a slow rainbow sweep; needs a look: amber pulses; problems: red double flashes |

`rgb-cues` is a small user service that talks to OpenRGB's SDK server through its own standard-library client (`openrgb_sdk.py`). Before the first cue it saves every device's mode and colors, and puts them back exactly when nothing is active. Modes are switched for the session only and never saved to the devices' flash. Short effects play over a waiting reminder and hand back.

The installer:
- turns on OpenRGB's SDK server at login, bound to 127.0.0.1, through OpenRGB's own autostart "custom arguments" setting (backing up `OpenRGB.json`), and restarts OpenRGB once if needed
- installs and starts the `rgb-cues` user service
- adds `UserPromptSubmit` and `Stop` hooks to `~/.claude/settings.json` (backed up, existing hooks kept) that time each Claude turn

Cues come from `rgb-cue <cue>`: `claude-done`, `update-ok`, `update-attention`, `update-problem`, `launch [#rrggbb]` (the launcher sends this when something runs), `reminder on|off [id]`. Try one by hand to see it. The Claude threshold is `RGB_CLAUDE_MIN_SECS` (default 45). Device matching is by name (`Keychron`/`keyboard` for the keyboard, the motherboard for the case); edit `KEYBOARD`/`CASE` in `rgb-cues` for other hardware.

Off: `systemctl --user disable --now rgb-cues` (the hooks then do nothing). Logs: `journalctl --user -u rgb-cues -f`.

## Crash notifications

- Only crashes of your own UID are shown. The same program notifies at most once a minute.
- Firefox crashes are caught too. Firefox handles its own crashes, so they never reach systemd-coredump; `crash-watch` checks for new dumps every 10 seconds instead. A crash just before a reboot notifies after the next login. Mute these with `crash-mute firefox`. To summarize a dump by hand, without its URL and telemetry IDs: `firefox-crash-info <file.dmp>`.
- `crash-mute <comm>` mutes a program, `crash-mute <comm> off` unmutes it, and `crash-mute` lists muted programs. `<comm>` is the COMM name from `coredumpctl list`.
- To diagnose by hand: `agent-launch "/diagnose-crash <pid>"`, or run `/diagnose-crash` inside Claude Code.
- To turn notifications off: `systemctl --user disable --now crash-watch`.

## Uninstall

```sh
systemctl --user disable --now crash-watch update-watch.path health-check.timer
kpackagetool6 -t Plasma/Applet -r io.github.mturbanek.claudeusage
rm ~/.local/bin/{agent-launch,agent-focus,agent-ask,ocr-region,remind,crash-watch,crash-mute,firefox-crash-info,agent-shortcut,claude-usage,update-check,update-watch,health-check,mic-level,launcher-emoji,launcher-games,launcher-sessions} \
   ~/.local/share/applications/{claude-agent,claude-focus,claude-ask,ocr-region}.desktop ~/.local/share/kio/servicemenus/claude-ask.desktop \
   ~/.config/fish/conf.d/agent.fish ~/.config/systemd/user/{crash-watch.service,update-watch.path,update-watch.service,health-check.service,health-check.timer} \
   ~/.agents/skills/{diagnose-crash,review-update,review-health,cachyos-system}
rm ~/.local/bin/{rgb-cues,rgb-cue,claude-turn-cue,lights} ~/.config/systemd/user/rgb-cues.service ~/.local/share/agent-kit/python/openrgb_sdk.py   # lighting cues; remove its two hooks from ~/.claude/settings.json
rm -r ~/.claude/skills/{diagnose-crash,review-update,review-health} ~/.local/state/agent-kit ~/.cache/agent-kit
```

Voice input:

```sh
systemctl --user disable --now voxtype voxtype-watchdog.timer
rm ~/.local/bin/voxtype ~/.local/bin/voxtype-watchdog ~/.config/systemd/user/voxtype.service \
   ~/.config/systemd/user/voxtype-watchdog.{service,timer}
rm -r ~/.config/voxtype ~/.local/share/voxtype   # config and model
```

To free the shortcuts, remove them in System Settings → Keyboard → Shortcuts → Claude Code, Ask Claude and Copy Text from Screen.
