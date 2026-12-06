# Changelog

## 2.28.1 — 2026-12-06
- **health-check: no false "suspend never woke".** When the Sunday timer was
  missed during sleep, it fired on wake and counted that sleep a fraction of a
  second before systemd-sleep logged the return. A sleep still unmatched in
  the running boot is now counted as woken.

## 2.28.0 — 2026-12-06
- **Slide-in entrance.** The launcher now slides in from the right edge of the
  screen to the centre, leaning into the move and straightening as it settles
  with a slight bounce, and slides back out to the right when closed. Launching
  something still flies the card up and fades it. `AGENT_LAUNCHER_ENTRY=drop`
  in the service's environment brings back the old drop-in; IPC
  `entry slide|drop` flips it until the next restart.
- `state()` reports the card's `cardX` and `slide`, for tests.

## 2.27.3 — 2026-12-05
- README demo is now AVIF (`docs/launcher-demo.avif`, 10-bit AV1, 1600x900,
  3.5 MB): WebP's 8-bit encoding turned the dark gradient wallpaper into
  blocky bands; AV1 keeps it smooth and the text sharp at a fifth of the size.
- Re-recorded. The 2.27.0–2.27.2 demos briefly showed an app's recent files
  while "weather" was being typed; they've been replaced in history and the
  demo now skips straight past that point.

## 2.27.2 — 2026-12-05
- Sharper README demo: re-recorded on the new wallpaper, cropped tight around
  the card and drawer and kept pixel for pixel (1600x900, no downscaling),
  WebP quality 90. Captions sit lower so tall cards never touch them.

## 2.27.1 — 2026-12-05
- README demo is now an animated WebP (`docs/launcher-demo.webp`, 1280x720,
  30 fps, 6.9 MB) instead of a GIF: full color, so the glass and gradient
  wallpaper no longer dither into a crosshatch. Re-recorded, still with a
  stand-in weather place.

## 2.27.0 — 2026-12-05
- **Weather place at install time.** `install.sh` asks once for your city when
  none is set (Enter skips), or takes `AGENT_WEATHER_PLACE` (and
  `AGENT_WEATHER_UNIT`) without asking. The unit now defaults to °F for US
  places and °C elsewhere. `launcher-weather --show` prints the place.
- `launcher-weather`: a place given with a region keeps it as typed ("Lyon,
  France", not the province); one retry on a network blip instead of "No weather".
- New README demo GIF with the weather scene, in the current theme (the demo
  uses a stand-in place).

## 2.26.0 — 2026-12-05
- **Weather.** Typing `weather` or `forecast` puts the weather on top, as a big
  row like the calculator's: now, today's high and low, the chance of rain for
  the rest of the day, feels-like. The peek drawer lists the next five days;
  `Enter` or a click opens the full forecast. From Open-Meteo through the new
  `bin/launcher-weather` (cached 10 minutes, last forecast shown offline); set
  your place once with `launcher-weather --set "City, ST" --unit F`.
- **Weather questions answered from real data.** `? will it rain tomorrow`
  hands Claude the forecast for your place (`launcher-weather --brief`), so it
  answers in 2–3 s instead of searching and guessing a city from the time zone.
- `launcher-peek` and `launcher-weather` added to the README's uninstall list.
- Smoke test: weather row and drawer, with a stub forecast (19 checks).

## 2.25.0 — 2026-12-05
- **Quick answers can search the web.** `? question` now lets Haiku run one
  web search when the answer depends on current information (news, weather,
  prices, latest versions). The card says "Searching the web" while it does,
  drops any preamble said before the search, and ends the answer with one
  clickable source. Questions it can answer itself don't search and stay fast
  (2–3 s; searched answers take 5–15 s). It's given today's date and time
  zone. `AGENT_LAUNCHER_WEB=0` turns it off. Timeout raised to 60 s.

## 2.24.1 — 2026-12-05
- New README demo GIF in the current look: title card, captions per mode,
  the thinking indicator and a streamed answer, folder walking with the
  peek drawer (1120x630, 20 fps, 48 s).

## 2.24.0 — 2026-12-05
- **Removed the OLED screensaver** (`share/screensaver/`,
  `agent-screensaver.service`) and its README section. If you turned it on,
  run `systemctl --user disable --now agent-screensaver.service` and delete
  `~/.local/share/agent-kit/screensaver` and that unit file.

## 2.23.1 — 2026-12-05
- README: rewrote the intro and added a "How it's built" section covering
  the languages, Qt/KDE modules and tools the kit uses.

## 2.23.0 — 2026-11-30
- **Slant matches the launcher's new look:** the selected tile's edge is lit
  from above (white-tinted at the top, fading into the accent down the sides,
  2.5 px) with a wide, soft accent glow, stronger than the launcher's since
  here it marks the selection; the other tiles get a faint lit edge instead
  of a flat rim. A blurred drop shadow on a padded layer replaces the dark
  rings. The caption chip is the launcher's glass (accent wash, lit edge) with
  a Medium title. Glass at 0.88 like the launcher; the lean straightening, the
  fade-in and the chip's resize use the launcher's motion tokens (the falling
  entrance and the shine stay hand-timed).
- Fixed: with three windows or fewer the side tiles were drawn at about 30%
  opacity (the end-of-row fade caught them though everything was in view).
  Only a row longer than the view fades now; two or three windows get three
  cells, the selection staying in the middle.
- KWin caches a switcher's QML until it restarts: after updating, the new
  Slant shows from the next login.

## 2.22.0 — 2026-11-30
- **Thinking indicator** (fresh style): while a quick answer is on its way,
  the answer panel shows the card's own shape thinking instead of shimmering
  placeholder lines. A small parallelogram in the mode colour swings its lean
  from one side to the other on the slow spatial spring, rounding its corners
  as it passes upright and breathing a little, beside "Thinking" and three
  slanted ticks that light in turn. The robot, the breathing mode tick and the
  footer text are unchanged; classic keeps the shimmer.
- IPC `thinkDemo true|false` shows or ends the waiting state without asking
  Claude (for testing and screenshots; ignored while a real question runs).

## 2.21.0 — 2026-11-30
- The lean carries inside the card (fresh style): the footer's mode dots are
  slanted ticks (the current mode's tick wide, in the mode colour), and the
  "Most used" / "All apps" captions move from the row's right to a header
  strip above their section, led by a small slanted accent and followed by a
  rule that fades out (it replaces the divider line). Classic keeps the dots
  and right-hand captions.
- Tried and dropped: a slanted tile behind every icon (too many small shapes)
  and roomier rows (60 px; with the headers it cost two visible rows).

## 2.20.0 — 2026-11-30
- **Motion tokens:** the launcher's UI animations take their timing from one
  table (`root.mo`) instead of numbers of their own: spatial (moving, popping
  in; springy), smooth (heights and resizes; decelerates), effect (opacity and
  colour; never overshoots) and exit (leaving; accelerates), each fast,
  default or slow, each a duration plus a cubic Bézier. Structured after
  Material 3 Expressive, but the spatial curves are the launcher's own: M3's
  overshoot only 1–2% and flattened the card's landing and the lean, so they
  peak at 13% (fast), 7% (default) and 11% (slow), close to what was tuned by
  hand. Pops are a little calmer than before; the highlight's trailing edge
  springs a little more. Character and ambient motion stays hand-timed (the
  robot, glyph tricks, shake, calculator pop, shine, blinks, pulses, the door
  and the card resize in step with it, fling, sparks).
- `AGENT_LAUNCHER_MOTION_SPEED` scales every token (`0.8` quicker, `1.5`
  slower, `plasma` follows Plasma's animation speed). Not Plasma's by default:
  it's often turned way down for snappy windows, which would cut the springs
  to a flicker. `ipc call launcher state` reports `motionSpeed`.
- Power buttons are legible again: 2.19.0 dimmed them to 38% and they
  smudged together; now 85% (100% on hover) at 18 px.

## 2.19.0 — 2026-11-30
- **New launcher look** (the "fresh" style, now the default): a 1 px edge lit
  from above, bright and tinted at the top and fading down the sides; a wash
  of the mode's colour down from the search row plus a glow from the top-left
  corner; a blurred drop shadow under the card; a softer, wider glow (toned
  down a little after a first try); larger corner radius (24). The selection
  pill sits inset, with a stronger edge, a lit top and a faint glow, and loses
  the side stripe. Titles are Medium and subtitles a step smaller; the search
  text is Light. Dividers fade out at both ends; the footer's version line and
  the power icons stay dim until needed. The peek drawer gets the same glass.
- Tried and dropped: a grain texture (made text harder to read) and a more
  see-through card (0.80; text less crisp). The card stays at 0.88.
- The drop shadow's layer reaches well past the card: sized to the card, it
  cut the shadow off where the lean pushes the lower-left corner outside the
  card's box, and the blur smeared that into a faint rectangle.
- Font: Inter first, then (new) Adwaita Sans, Geist, Fira Sans.
- `AGENT_LAUNCHER_STYLE=classic` keeps the old look; IPC `style fresh|classic`
  flips it live. `ipc call launcher state` now reports `font` and `style`.

## 2.18.0 — 2026-11-26
- **OLED screensaver** (opt-in, `agent-screensaver.service`, `share/screensaver/`):
  slow aurora curtains on black with a dim wandering 12-hour clock, colored by time of
  day (the Plasma accent by day). Shows after 3 minutes idle (Quickshell
  IdleMonitor), but not while a Wayland idle inhibitor or a Plasma
  inhibition (PowerDevil `HasInhibition(4)`, which is what
  `org.freedesktop.ScreenSaver` callers like games get) is active, nor over
  the lock screen. Any input dismisses it, and the waking key is swallowed.
  Drawn at a third of the resolution, 24 fps.
- install.sh installs it (compiling the shader with qsb when available) but
  doesn't enable it; the README has the Plasma timings it needs (no
  dimming, lock at screen-off). Testing IPC: `ipc call screensaver
  start|stop|state` (not `show`: qs takes that as its own `ipc show`).

## 2.17.0 — 2026-11-24
- **Slant**, an Alt+Tab switcher in the launcher's style (`kwin/slant`, KWin
  task switcher `agent-kit-slant`). Floating glass tiles cut to the
  launcher's lean, each with a soft shadow; the selected window sits in the
  middle with a rim and glow in the Plasma accent color (`Kirigami.Theme
  .focusColor`, the accent itself; `highlightColor` is a darker shade), and
  neighbours shrink and darken. Opening, the tiles fall in from above the top
  of the screen, the selected one first, each at its own speed and tilt,
  landing a touch low and settling; a shine then sweeps across the selected
  tile. The row leans into the motion as it slides and springs back upright.
  The title sits on a small slanted chip. No sounds: it runs inside KWin.
- install.sh installs it with `kpackagetool6` but doesn't select it; it
  points you at System Settings → Task Switcher if it isn't selected.

## 2.16.2 — 2026-11-22
- README: a demo GIF of the launcher going through every mode
  (`docs/launcher-demo.gif`).

## 2.16.1 — 2026-11-21
- Launcher: closing it left a small frosted rectangle on the desktop. The blur
  strips fold onto a 40×16 patch when unused, and the window kept that blur
  region while hidden on the background layer, above the wallpaper, until a
  click on the desktop covered it. The window now has no blur region while
  it's hidden.
- `state()` reports the window (layer, card opacity, blur strips and region),
  and the smoke test checks the blur is there when open and gone when closed.

## 2.16.0 — 2026-11-21
- Weekly health check covers the launcher: its QML warnings and errors since
  the last launcher install, grouped (a broken feature usually only shows
  there), and each run's average CPU (over 5% means a runaway loop: a finished
  run of 10+ minutes is worth a look, the current one is a problem). The
  report lists the last ten long runs. Quickshell's portal warning at every
  start is in `share/health-noise`; add that line to your own
  `~/.config/agent-kit/health-noise`, which install.sh leaves alone.
- `/review-health` knows how to follow up launcher findings.

## 2.15.0 — 2026-11-21
- `tests/launcher-smoke`: runs the checkout's launcher in a throwaway
  Quickshell instance and checks opening, app search, the calculator, folder
  walking, the peek drawer (image URL, text, folder, unreadable folder, a
  failing `launcher-peek`), closing, and the log for QML warnings. It fails on
  the 2.14.0 image bug and the 2.14.1 respawn loop. The launcher's `state()`
  IPC now also reports mode, selection, version and the peek drawer, and
  `AGENT_KIT_BIN` points it at helpers elsewhere.
- Launcher fix found by the test: Quickshell reports a screens change just
  after startup, and re-homing the window for it closed a launcher opened in
  its first ~1.5 s (Meta+Space when the service wasn't running starts it and
  opens it at once, so it flashed and vanished). A re-home now waits until the
  launcher is closed.
- Folders you can't read say "Can't read …" when walking `~/` paths, and the
  peek drawer says "Can't read · no permission", instead of showing them as
  empty.

## 2.14.3 — 2026-11-21
- Launcher: the footer shows agent-kit's version ("agent-kit 2.14.3") in apps
  mode with an empty box. install.sh writes it to the launcher's `VERSION`
  file from this changelog's newest heading.

## 2.14.2 — 2026-11-21
- Launcher, peek drawer: when `launcher-peek` gave no answer (crash, timeout),
  the launcher respawned it in a tight loop while the selection stayed put
  (~2,500 processes a second in a test). It now reruns only when the selection
  has moved on, and hides the drawer for a failed preview.
- `launcher-peek` always answers with JSON (`{"kind": "none"}` on any error)
  and skips transcript lines that aren't objects.
- Peek thumbnails unused for 30 days are pruned from `~/.cache/agent-kit/peek`.

## 2.14.1 — 2026-11-21
- Launcher, peek drawer: image previews load again. 2.14.0 keyed peek
  requests as `f:<path>` and the image URL was built from that key
  (`file://f/home/...`); the key and the file path are now separate fields.

## 2.14.0 — 2026-11-20
- Launcher, peek drawer for **Claude sessions** (`c` mode): the selected
  session's last prompt (YOU) and the start of Claude's reply (CLAUDE), with
  its folder and age. Read from the end of the transcript, ~20 ms.
- Launcher, peek drawer for **apps**: the app's recent files, newest first,
  merged from KDE's activity history and `~/.local/share/recently-used.xbel`
  (matched on the desktop id, its last part, or the Exec binary). `Tab`
  moves into the list, `↑`/`↓` pick, `Enter` opens the file in that app
  (`kstart --application … --url …`), `Esc`/`⇧Tab`/`←` come back; a click
  opens one. It appears only once you've typed or moved the selection, and
  only for apps with recent files, so opening the launcher stays calm.
- `launcher-peek` gained `--session ID` and `--app DESKTOP-ID EXEC`.

## 2.13.0 — 2026-11-20
- Launcher: **sounds**. A soft rising two-note chime when it opens, a
  falling one when it closes, and a whoosh on every mode switch and folder
  step, panned left or right the way the sliding door moves. Played with
  QtMultimedia's SoundEffect (no process per sound, so the whoosh lands with
  the door). The sounds are synthesized by
  `share/launcher/sounds/make-sounds.py` (numpy), no samples to license.
- Toggle three ways: type `sounds` or `mute` for a row that shows the state
  and flips it on Enter without closing the launcher (turning them on plays
  a preview); `Ctrl+M` anywhere in the launcher, confirmed in the chip; and
  automatically quiet while Plasma's Do Not Disturb is on. The choice is
  kept in `~/.local/state/agent-kit/launcher-settings.json`;
  `AGENT_LAUNCHER_SOUNDS=0` still turns every sound off, the voice chime too.

## 2.12.3 — 2026-11-16
- Launcher: footer chips draw Shift, Enter, Tab, Backspace and arrows with
  the Nerd Font's keyboard icons instead of Unicode arrows (those came from a
  fallback font and were hairline thin); letters and "esc" stay text.

## 2.12.2 — 2026-11-16
- Launcher: footer key hints restyled. The 3D keycaps (border, dark lip, one
  cap per key) are now one flat chip per shortcut, slanted like the card and
  the row's action chip, with compact symbols: ⇥ for Tab, ⇧⇥, ⇧↵, esc.

## 2.12.1 — 2026-11-15
- Launcher: the peek drawer never reaches past the card. On a short card
  (one result) it uses all but 8 px top and bottom, centred, instead of a
  220 px minimum that hung below the card.
- Launcher: the glass is a little more opaque (card and drawer at 88%
  instead of 80%), so what's behind reads less through it.

## 2.12.0 — 2026-11-15
- Launcher: the peek panel is now a **drawer** that pulls out of the card:
  flush against the card's slanted right edge, square where it meets the
  card and rounded outside, with a shadow in the seam. Opening, its outer
  edge leads and the contents ride along behind a mask that ends at the
  card's edge, so it slides out from under the card.
- The drawer is sized to what it shows: one 22 px row per folder entry (and
  "+ N more" when they don't all fit), the text's line count, or the
  image's proportions, up to the card's height; it resizes smoothly as you
  move between files. Fixes a long folder listing running past the panel
  (the glyph font made rows taller than the space they were given).
  `launcher-peek` counts a folder's entries without hidden ones.
- Blur: card and drawer share one list of blur strips, and unused strips
  fold onto a small patch inside the card instead of going to zero size
  (a second list, or zero-size strips, left regions unblurred; 1 px
  regions made KWin's blur fail to allocate framebuffers).

## 2.11.0 — 2026-11-15
- Launcher: **peek panel**. When a file or folder row is selected (Files
  mode or file search results), a panel slides out beside the card at the
  same slant, blurred like the card: an image, a PDF's first page, a video
  frame, a text file's first lines, or a folder's contents, with type, size
  and age underneath. It stays out while you move between files (the new
  preview fades in), slides away on other rows, and a click opens the file.
  New helper `bin/launcher-peek` describes a file as JSON; PDF and video
  thumbnails (pdftoppm, ffmpegthumbnailer) are cached in
  `~/.cache/agent-kit/peek` by path and mtime.

## 2.10.2 — 2026-11-15
- Launcher, Files: clicking a folder (or Enter) goes into it instead of
  opening Dolphin; Shift+Enter opens it in Dolphin. The mouse's Back button
  goes up a level, so folders can be walked with the mouse alone.

## 2.10.1 — 2026-11-15
- Launcher: fix an invisible, input-eating launcher after a restart. The
  window could come up hidden (a `systemctl restart` racing Quickshell's own
  reload of the changed file), and opening then marked it shown with nothing
  on screen. Opening now puts the window back on a real screen first, and
  the launcher settles its window onto a screen shortly after starting.

## 2.10.0 — 2026-11-15
- Launcher: **file search** — every file and folder under `~` by name, from
  3 letters, in a Files section below the other results (up to 3). The list
  comes from `fd` (hidden, git-ignored, Wine-prefix and game-install paths
  skipped), read in the background at startup and at most once a minute
  when the launcher opens; matching is in memory.
- Launcher: **walk folders** by typing a path (`~/` or `/`): the list is that
  folder, filtered by what follows the last slash; Tab goes in, Shift+Tab or
  Backspace after a slash goes up, sliding like a mode switch and selecting
  the folder you came from. Enter opens, Shift+Enter shows a file in Dolphin.
- Launcher: **app actions** (New Private Window, Steam Library, Spectacle
  Capture Region…) searchable as "firefox private" or by name; Shift+Enter
  on an app lists its actions under it.
- Launcher: commands, games, resumed Claude sessions and Dolphin now start
  through `kstart`, in their own systemd unit. Started directly they stayed
  in agent-launcher.service's cgroup, so restarting the launcher (every
  install) killed them, including a Claude Code session resumed from `c`.

## 2.9.0 — 2026-11-15
- Launcher: a Lock button joins Sleep / Shut down / Restart in the footer
  (first in the row, locks at once via `loginctl lock-session`).

## 2.8.1 — 2026-11-15
- Launcher: the Sleep / Shut down / Restart buttons get tooltips (a small
  bubble above the button after a short hover; the rightmost aligns right to
  stay inside the card). The footer no longer echoes the hovered name.

## 2.8.0 — 2026-11-15
- Launcher: Sleep, Shut down and Restart buttons at the right of the footer
  in apps mode. Sleep suspends at once; Shut down and Restart need a second
  click within 3 s (the button glows red and the footer says "Click again…").
  They go through ksmserver (`org.kde.Shutdown`), so apps close and the
  session is saved as with Plasma's own menu.

## 2.7.2 — 2026-11-15
- Launcher: Claude session titles get matched-letter highlighting like every
  other list (they were skipped along with the typed-text rows). The typed
  command in Run is flagged `literal` and stays plain.

## 2.7.1 — 2026-11-15
- Launcher: past commands in Run mode get the green terminal icon too (they
  were white).

## 2.7.0 — 2026-11-15
- Launcher: launching flings the selected row's highlight off to the right
  on the card's lean as a streak in the mode's color, with a parallelogram
  ripple spreading from the row underneath (in step with the keyboard's
  rgb-cue ripple). Emoji picks still throw a handful of that emoji.
- Launcher: a click just beside the card closes it again. The results list
  reaches 240 px past the card so leaning rows aren't clipped, and as a
  Flickable it swallowed presses there; it's no longer interactive and the
  mouse wheel over the card scrolls it instead.
- Launcher: an empty Run box has no row selected (Enter does nothing until
  Down or typing), so Meta+Space → Right → Enter can't re-run the last
  command by accident. Run history keeps the 50 newest commands.
- Launcher: no fling from the hidden list while Claude's answer panel is
  showing; app launches are no longer written to the launcher's own history
  (unused since 2.6.0).

## 2.6.0 — 2026-11-15
- Launcher: matched letters are highlighted (bold, in the mode's color) in
  result titles.
- Launcher: the selected row carries a chip saying what Enter does (Open,
  Switch, Run, Resume, Play, Copy, Ask); the footer keeps the other keys.
- Launcher: recent files and folders (KDE's activity history) show up in the
  normal search on a clear match, up to 3; Enter opens, Shift+Enter shows a
  file in its folder.
- Launcher: "Most used" was frozen on Nov 11. kstart doesn't report launches
  to KDE (only Plasma's taskbar, Kickoff and KRunner do), and KDE's cached
  scores never decay until the app is launched again. Launches from here are
  now registered with KDE (as Kickoff does, so Kickoff benefits too), and
  apps are ranked from the individual launch events of the last 90 days,
  each worth half as much per week of age.
- Launcher: run mode keeps a history of commands run from it, newest first
  and filtered as you type; Enter on an empty box re-runs the newest,
  Shift+Enter puts a past command in the box to edit. Run is now one door
  right of apps (apps → run → windows → sessions → ask → calc → emoji).
- Launcher: emoji Enter copies (clipboard and primary selection) instead of
  pasting; `launcher-paste` and the installer's ydotool setup are gone.
- Launcher: hovering only selects a row after the pointer really moves. A
  resting pointer used to grab the selection as rows reshuffled under it
  while typing, so Enter ran the wrong row.

## 2.5.1 — 2026-11-15
- Launcher: dropped the `v ` clipboard-history mode (and its place in the
  Left/Right cycle and the app search). `launcher-paste` loses `--klipper`;
  emoji mode still pastes through it. Ask Claude about the clipboard
  (Meta+Ctrl+`) is unchanged.

## 2.5.0 — 2026-11-15
- Launcher: opens gliding down-left along its lean, leaning harder and
  straightening as it lands; closes back up-right.
- Launcher: a faint shine sweeps across the glass once as it opens, at the
  card's angle.
- Launcher: the card resizes on the sliding door's timing, so the outline
  grows or shrinks in step with the mode switch.
- Launcher: mode dots (`‹ ● ● … ›`) at the footer's left show where you are
  in the Left/Right cycle; the active pill glides to the new mode and pulses
  while Claude answers or the mic listens. Click a dot or chevron to switch.
  Replaces the "← → Modes" hint and the single footer dot.
- Launcher: the selection highlight stretches toward the row it moves to
  (leading edge 110 ms, trailing 260 ms) and snaps back.

## 2.4.0 — 2026-11-15
- Launcher: the card is a parallelogram leaning like `/` (`slant` near the
  top of `shell.qml`; 0 gives back the rectangle). Background, glow, rotating
  border and selection highlight follow the lean, and rows step left down
  it. The frosted blur is a stack of thin strips, because Quickshell regions
  are rectangles only.
- Launcher: `Left`/`Right` mode switches are sliding doors. The old mode is
  snapshotted and slides out while the new one slides in from the arrow's
  side, clipped to the card, with a bright seam on the leading edge (420 ms;
  instant when Plasma animations are off).

## 2.3.2 — 2026-11-13
- Voice: new `voxtype-watchdog` (user timer, every minute) restarts Voxtype
  when it is stuck in an audio-stream error loop. After a wake with the TV
  having been off, Voxtype 1.1.1 kept its dead output stream and logged
  `alsa::poll() returned POLLERR` ~780k times a second for hours (about
  15% CPU in voxtype and 15% in journald, and older journal entries rotated
  out) without exiting. At most 3 restarts in 30 min, then the unit fails so
  the health check reports it. Installed by `voice/install.sh`.

## 2.3.1 — 2026-11-12
- Launcher: dropped the `g ` games mode (and its place in the Left/Right
  cycle). Games still come up in the normal app search.

## 2.3.0 — 2026-11-12
- Launcher: `w ` lists open windows (KWin's window runner over D-Bus) and
  `Enter` switches to one; typing an app's name also shows up to 2 of its
  open windows below the app.
- Launcher: `g ` lists installed games from Steam (every library; Proton
  and runtimes left out) and Faugus (`faugus-launcher --game`); games also
  rank in the normal app search. New helper `launcher-games`.
- Launcher: `c ` lists the 40 most recent Claude Code sessions by name or
  first prompt, with folder and age; `Enter` resumes one in its folder
  (`agent-launch --resume`). New helper `launcher-sessions`, cached in
  `~/.cache/agent-kit/launcher-sessions.json`.
- Launcher: `Left`/`Right` in an empty box step through the modes.
  "Windows", "Games" and "Claude Code Sessions" rows switch modes too.

## 2.2.2 — 2026-11-11
- Usage widget: the weekly meter showed 0% because the usage API now lists
  per-model weekly caps (e.g. Fable) in the same "weekly" group, and the
  last one won. `claude-usage` now prefers the unscoped (overall) limit.

## 2.2.1 — 2026-11-11
- Launcher: the pinned most-used apps are compact rows (smaller icon and
  title, no subtitle), with small "MOST USED" / "ALL APPS" captions at the
  right of each section's first row and a slightly stronger divider.

## 2.2.0 — 2026-11-11
- Launcher: your 3 most-used apps (`pinnedTop`) are pinned above the A–Z
  list when the search box is empty, with a divider between them; they are
  not repeated in A–Z.

## 2.1.0 — 2026-11-11
- Launcher: with the search box empty it now lists every app A–Z instead
  of the 8 most used. The list stays 8 rows tall and scrolls (mouse wheel,
  arrow keys, new `PageUp`/`PageDown`); the selected row is kept in view.
  Typing still ranks matches by name and usage as before.

## 2.0.2 — 2026-11-11
- Launcher: Meta+Space showed nothing after sleep when the only display
  (a TV) turned off with it. Qt parks the window on a placeholder screen
  and Quickshell never moves the layer surface back, so the launcher now
  recreates its window on a real screen whenever the screen list changes
  (1.5 s debounce). New debug IPC calls: `screens`, `rehome`.

## 2.0.1 — 2026-11-11
- Launcher: the footer's status dot could stay dimmed after Claude
  answered or the mic stopped (its reset used `parent` inside an animation,
  a ReferenceError logged each time).

## 2.0.0 — 2026-11-11
Voice is now part of the launcher; the separate dictation add-on is gone.
- `dictation/` is now `voice/`: `voice/install.sh` installs Voxtype as a
  headless speech engine for the launcher's `Alt+Z` (no overlay, no beeps,
  no hotkeys, nothing typed). Re-running it on a machine with the old
  add-on unbinds its keys and removes its units, overlays and helpers.
- Removed: the `Meta+Z` / `Meta+Ctrl+Z` / `Meta+Alt+Z` / `Meta+Shift+Z`
  dictation keys, spoken reminders (`Meta+N`, `remind --from-voice`),
  Voxtype's orb overlay, the dictation HUD, `dictation-osd-theme`,
  `dictation-status`, `dictation-clean`, `dictation-agent`,
  `dictation-cancel`, and the red/amber dictation lighting scenes.
  `remind` still works typed.
- The launcher reads its colors from kdeglobals itself (accent, text,
  muted, and the negative color for listening) and follows scheme changes
  live, instead of the theme file the dictation overlay wrote.
- `./install.sh` now sets up ydotool (with the wait-for-uinput drop-in)
  when the package is installed, since the launcher's paste uses it.
- Voxtype config v7: osd off, output to clipboard only as a fallback, 60 s
  max, no profiles; the soft "subtle" tones stay on for mic open and close.
- Sounds: the launcher plays Plasma's `completion-success` tone when the
  transcript arrives and `completion-partial` when nothing was heard
  (`AGENT_LAUNCHER_SOUNDS=0` mutes them).
- Measured: one Quickshell process instead of three (about 300 MB less
  RAM), and no overlay costs while listening (Voxtype's orb used ~14% of a
  core and ~170 MB of VRAM while recording).

## 1.17.2 — 2026-11-11
- kde-tiling: starting dictation reflowed every tiled window. KWin reports
  Quickshell's layer surfaces (Voxtype's orb, the dictation HUD) as normal
  windows, so Polonium tiled them, halving the other windows and leaving
  the layout broken afterwards. `IgnoreWindowClasses` now adds
  `quickshell` to Polonium's defaults. An existing install records the
  setting's original value in its restore state when `install` runs again,
  so `kde-tiling restore` still puts everything back. Polonium reads its
  settings only when it loads: re-run `kde-tiling install`, or log out and in.

## 1.17.1 — 2026-11-11
- Dictation: ydotoold failed its first start at every login ("failed to
  open uinput device: Permission denied"). The user manager starts a few
  ms before logind grants the uaccess ACL on /dev/uinput; `Restart=`
  recovered 0.1 s later, so typing worked, but each login logged a failed
  unit. `dictation/install.sh` now adds a drop-in
  (`ydotool.service.d/wait-for-uinput.conf`) that waits up to 10 s for
  the device to become writable.

## 1.17.0 — 2026-11-11
- Launcher voice: saying "open Firefox" (or launch/start, "open the file
  manager", "open up Steam") or just "Firefox" opens the app without
  pressing Enter, when the match is clear. Bare names need a match from the
  start of one app's name with no close runner-up; system actions (sleep,
  shut down…) are never run from voice. The name shows for 350 ms first,
  and any key press cancels.
- Debug IPC: `wouldOpen <transcript>` says what a transcript would open,
  without launching anything.

## 1.16.1 — 2026-11-11
- Launcher: a mode prefix (`?`, `=`, `>`, `:`, `v `) switches the mode but
  is no longer left in the search box. The box shows a placeholder for the
  mode ("Ask anything…", "Search your clipboard…") until you type, and
  `Backspace` in an empty box goes back to apps (the footer shows a
  `⌫ Back` keycap while that works). Voice input, the
  Clipboard/Emoji rows and `agent-launcher open "? text"` all go through
  the same path. Debug `state` now includes `prefix`.

## 1.16.0 — 2026-11-11
- Quick answers in the launcher: `? question` + `Enter` streams a short
  Markdown answer from `claude -p` (Haiku, no tools, nothing saved) into
  the card. `Enter` again copies it, `Shift+Enter` continues in Claude
  Code, `Esc` stops. Shimmering placeholder lines while it thinks, typing
  dots while it streams. The robot's eyes dart and its antenna pulses
  while it thinks, it talks as the answer comes in, and hops when done.
  Claude's stdin is /dev/null: an open, silent stdin made `claude -p` wait
  3 s before starting (first words now ~0.7 s instead of ~3.8 s).
- New look: frosted glass (KWin blurs behind the card via
  ext-background-effect), a light sheen on the top edge, a footer that
  shows what the keys do right now as keycaps (and the prefixes when the
  box is empty), rows that cascade in, a gradient selection.
- Calculator answers are one big number that pops when it changes.
- Level bars replace the mic while you speak (new `mic-level`, reading the
  mic through PipeWire alongside Voxtype), and the card's glow follows
  your voice.
- Weekly health check: `health-check` + `health-check.timer` (Sundays) +
  `/review-health` skill + `~/.config/agent-kit/health-noise`. Notification
  with the count, the top three findings and **Review with Claude**; it
  also plays the update lighting cues.
- Fix: `remind`'s confirmation unit exited 1 whenever the notification was
  dismissed instead of cancelled, logging a failed unit each time.
- Debug IPC: `enter [shift]` presses Enter; `state` includes the answer.

## 1.15.0 — 2026-11-11
- Launcher clipboard mode (`v `): Klipper's history, searchable; `Enter`
  pastes into the window you came from, `Shift+Enter` only copies. New
  `launcher-paste` puts the text on the clipboard and primary selection and
  sends `Shift+Insert` through ydotool, so it pastes in GUI apps and
  terminals alike.
- Emoji mode (`:`): Plasma's emoji dictionary (via new `launcher-emoji`, no
  download), searched by name and keyword, most used first. The search icon
  becomes the emoji you're on and hops to each new one, and picking one
  throws a burst of that emoji instead of sparkles.
- Home controls in the app search: `tv on`/`tv off` (lgtv-sleep), `lights
  on|off|<color>|#hex|<profile>` with color swatches, `nas`. Lighting rows
  skip the keyboard ripple so rgb-cues can't restore over the new color.
- New `lights` command (RGB add-on): one color on every OpenRGB device, or a
  profile, through the SDK server.
- "Clipboard History" and "Emoji" are searchable and switch into their modes.

## 1.14.0 — 2026-11-11
- Launcher look: opens with a small springy drop and closes with a swoosh
  up when something runs. Each mode tints the card (Plasma accent for
  apps, Claude orange, calc teal, run green, theme red while listening),
  cross-faded, with a slowly turning gradient border: soft in every mode,
  brighter and faster in Ask Claude and while listening.
- Personality: the search icon hops as you type and spins into each new
  mode; Ask Claude has a drawn robot that bobs, blinks, glances around
  and peeks at what you type. The empty box greets you by time of day or
  offers a tip; a shrug when nothing matches; a head-shake when Enter has
  nothing to run; "Copied ✓" for calc results.
- Launching: sparkles burst from the icon, it leaps, and the keyboard
  ripples in the mode color through the new `rgb-cue launch [#rrggbb]`.
- Selection overshoots slightly; the selected icon pops and wiggles.
- UI font is Inter when installed (else Fira Sans), with tabular numbers.
- Motion turns off when Plasma's animation speed is set to instant.
- Debug IPC: `sparkle` and `nope` play those effects without running
  anything.

## 1.13.0 — 2026-11-11
- `kde-tiling` (opt-in; the installer only copies it): keyboard-driven
  tiling on Plasma with Polonium, 5 desktops, gaps, dimmed inactive
  windows, and the keys in the README. `restore` puts back every key and
  setting it touched; `status` lists them.
- The Polonium download is checked against the release's SHA-256.
- The restore record is saved before and after each step, so a run that
  fails halfway can still be undone.
- Launchers (kitty, Firefox, Dolphin) whose .desktop isn't installed are
  skipped instead of binding a dead key.
- Gaps were never applied: KWin's `loadScript` is overloaded and
  python-dbus picked the one-argument form. The signature is now explicit.
- Meta+Shift+Tab was left bound to both "previous desktop" and KWin's
  "Walk Through Windows (Reverse)": the key was looked up as Qt's Backtab,
  but kglobalaccel stores it as Shift+Tab.

## 1.12.0 — 2026-11-11
- Launcher voice input: `Alt+Z` or the mic button records through the
  dictation add-on's Voxtype daemon and puts the transcript in the search
  box instead of typing it anywhere. "Ask Claude …" maps to `?`, spoken
  math and conversions to `=` (qalc-friendly: "in" → "to", "percent of" →
  "% *", "divided by" → "/"), "open X" to X; a prefix typed first is kept.
  Esc or closing the launcher cancels the recording; "Nothing heard" when
  VAD drops it. `agent-launcher voice` opens it already listening.
- Launcher search was ranked one change behind: `refresh()` could run
  before the mode/argument bindings saw the new query (most visible when
  typing `=` or `?`). It now runs after them.

## 1.11.0 — 2026-11-11
- Launcher (`Meta+Space`, `agent-launcher.service`): a Quickshell app
  launcher with fuzzy, usage-ranked app search, inline arithmetic, qalc
  (`=`), Ask Claude (`?`), run in kitty (`>`), and system actions. The
  installer sets it up when Quickshell is present (`LAUNCHER_SHORTCUT` to
  change the key).
- `agent-launcher` starts the service if it isn't running instead of doing
  nothing.
- A click outside the launcher closes it.
- Calculator: a result is only shown for the expression it was computed for,
  and an edit made while qalc was busy is calculated when it finishes (it
  used to be dropped, so Enter could copy an older answer).
- Search: letters scattered across several words no longer match ("fire"
  listed LibreOffice Writer), and once anything matches a word start, loose
  substring matches are dropped.
- With arithmetic in the query, the app list is cut to fit the window.
- App icons load on the GUI thread. Loaded on Qt's pixmap reader thread,
  theme icons could come back as the generic fallback (logged as "Cannot
  create children for a parent that is in a different thread"), and the
  bad result stayed cached until the service restarted.

## 1.10.1 — 2026-11-08
- Dictation HUD: the mode badge showed "Dictate" when a recording used the
  same profile as the one before it (e.g. Meta+Alt+Z twice in a row), because
  the cached profile didn't change and the badge was never updated. The cache
  is now cleared at the start of each session.

## 1.10.0 — 2026-11-08
- Dictation HUD (`dictation-hud.service`): a click-through Quickshell overlay
  around Voxtype's orb, separate from Voxtype's own files. A mode badge
  (Dictate / Clean up / Ask Claude / Reminder) that follows the profile
  Voxtype will use; an elapsed timer and a bezel that fills toward
  `max_duration_secs`, amber with 30 s left and red for the last 10;
  a spinner and "Claude is tidying…" while a Claude step runs (Voxtype
  reports that as still transcribing); and a short result caption
  ("Cleaned up", "Typed as spoken (cleanup timed out)", "Nothing heard",
  "Cancelled", "Opening Claude Code…", "Reminder · Fri 9:00 AM").
- New `dictation-status` (scripts report steps and results to the HUD) and
  `dictation-cancel` (Meta+Shift+Z, so a cancel shows as one).

## 1.9.0 — 2026-11-08
- Lighting cues (optional, `rgb/install.sh`): the `rgb-cues` user service
  drives OpenRGB devices through a standard-library SDK client. Red breathing
  keyboard while dictation listens, amber while transcribing, amber breathing
  while a reminder is up, accent pulses when a Claude turn of 45 s or more
  finishes (Claude Code hooks via `claude-turn-cue`), and a rainbow sweep,
  amber pulses or red flashes after updates. Device state is saved and
  restored exactly; modes are never written to flash.
- The installer enables OpenRGB's local SDK server through its autostart
  custom arguments.

## 1.8.0 — 2026-11-08
- `Meta+`` now focuses the existing Claude Code window (restoring it and
  switching desktops), minimizes it if it's already focused, and only opens
  one if none exists (`agent-focus`, via a KWin script). `Meta+Alt+`` opens
  a new window.
- Reminders: `remind <when> <what>` with simple times or natural language
  (Claude Haiku), list/cancel, snooze; `Meta+N` takes a spoken reminder
  through a new `remind` dictation profile (config v5).

## 1.7.0 — 2026-11-08
- Copy text from screen: `Meta+Shift+T` (`ocr-region`) OCRs a selected region
  to the clipboard via Spectacle + tesseract, with dark-theme image prep and an
  "Ask Claude" action on the notification.

## 1.6.0 — 2026-11-08
- Dictation overlay redesigned: a frameless frosted-glass orb (Quickshell
  frontend) with an accent ring that swells with your voice, an inner
  tracker ring and a mic/hourglass glyph, replacing the GTK4 waveform strip.
- Colors follow the KDE color scheme: `dictation-osd-theme` builds a
  "plasma" style package from kdeglobals; a path unit regenerates it on change.
- The installer fetches the overlay QML from Voxtype's signed source archive.

## 1.5.0 — 2026-11-08
- Dictation: `Meta+Ctrl+Z` has Claude Haiku tidy the text before typing
  (`dictation-clean`), `Meta+Alt+Z` opens Claude Code with the spoken prompt
  (`dictation-agent`), `Meta+Shift+Z` cancels.
- Say "submit" to press Enter; silent recordings are dropped (energy VAD);
  word replacements; on-screen mic overlay (voxtype-osd, verified like the
  main binary) replaces the recording notification.
- The installer upgrades a config it wrote earlier, keeping a backup.

## 1.4.0 — 2026-11-08
- Optional local dictation: `dictation/install.sh` installs Voxtype (Whisper
  large-v3-turbo on Vulkan) with GPG and SHA-256 verification, a KDE-friendly
  config (toggle mode, ydotool typing via uaccess, media pause, beeps), user
  services, and a `Meta+Z` shortcut.

## 1.3.0 — 2026-11-08
- Update check: `update-watch.path` notices every pacman run, holds off idle
  sleep while it runs, and then `update-check` verifies initramfs and boot files
  for updated kernels, and reports scriptlet errors, unexpected warnings,
  `.pacnew` files, pending rebuilds and reboot needs. A notification offers
  **Review with Claude** (new `/review-update` skill). Known-harmless messages
  go in `~/.config/agent-kit/update-noise`; `post-update.d` hooks run after each check.
- Ask Claude: `Meta+Ctrl+`` (`agent-ask`) asks about the clipboard (text or an
  image), and Dolphin gains **Ask Claude about this** for files and folders.
- `agent-shortcut` can bind any launcher: `agent-shortcut KEY DESKTOP_ID NAME`.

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
