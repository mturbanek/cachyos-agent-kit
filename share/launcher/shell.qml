// agent-kit launcher: a keyboard-first app launcher in Quickshell, themed from
// the Plasma color scheme (kdeglobals, followed live).
//
//   (text)      apps, ranked by fuzzy match + how often you open them;
//               plain arithmetic is answered inline (Enter copies it)
//   ? text      ask Claude: Enter streams a short answer into the card (Haiku;
//               AGENT_LAUNCHER_MODEL to change; one web search when the
//               question needs current info), Enter again copies it,
//               Shift+Enter continues in Claude Code (agent-launch)
//   = expr      qalc: units, conversions, functions ("= 3 ft to cm")
//   > cmd       run a command in kitty
//   : text      emoji (Plasma's emoji list); Enter copies it
//   w text      open windows (KWin's window runner); Enter switches to it
//   (games from Steam and Faugus show up in the app search too)
//   c text      recent Claude Code sessions; Enter resumes one in its folder
//   ~/ or /     walk folders: Enter/click/Tab into, Shift+Tab or mouse Back up,
//               Shift+Enter opens in Dolphin
//   (a selected file or folder pulls a peek drawer out of the card: preview + details)
//   (files and folders under ~ by name, and app actions like "firefox
//   private", show up in the app search; Shift+Enter on an app lists its actions)
//   lock / sleep / restart / shut down / log out   are searchable too, and so
//   are the home controls: tv on/off (lgtv-sleep), lights on/off/<color>
//   (bin/lights, OpenRGB), nas (opens the NAS mount)
//   Alt+Z (or the mic)  speak instead of typing (voice add-on: voice/install.sh)
//   Ctrl+M (or "sounds")  launcher sounds on/off: open/close chime, mode whoosh
//
// Voice: "open firefox" (or launch/start) or just "firefox" opens the app
// right away when the match is clear; anything else lands in the box.
// Keys: Up/Down (or Ctrl+J/K, Tab) select, Enter runs, Esc closes. A typed
// prefix switches the mode without staying in the box; Backspace in an
// empty box goes back to apps, and Left/Right in an empty box step through
// the modes.
// Toggled by:  qs -p ~/.local/share/agent-kit/launcher ipc call launcher toggle
// Run by agent-launcher.service. Launch counts: ~/.local/state/agent-kit/launcher-history.json

import QtQuick
import QtQuick.Effects
import QtMultimedia
import QtQuick.Shapes
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

ShellRoot {
    id: root

    readonly property string rt: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
    readonly property string home: Quickshell.env("HOME")
    readonly property int maxRows: 8
    readonly property int pinnedTop: 3   // most-used apps above the A–Z list

    property bool shown: false
    property string query: ""
    property var results: []
    property int sel: 0
    property var history: ({})      // desktop id -> { n: count, t: last ms }
    property var kdeUsage: ({})     // desktop id -> recent launches, each halved per 7 days old (see usage)
    property string calcOut: ""     // qalc / inline arithmetic result

    // ---- palette: from the Plasma color scheme (kdeglobals) -------------------
    // Breeze Dark values stand in for anything the scheme doesn't set.
    property color cAccent: "#3DAEE9"           // [General] AccentColor, else the selection color
    property color cFg: "#FCFCFC"               // [Colors:View] ForegroundNormal
    property color cMuted: Qt.rgba(0.63, 0.66, 0.69, 0.7)   // ForegroundInactive at 70%
    property color cRec: "#DA4453"              // ForegroundNegative: listening red
    // Translucent: KWin blurs what's behind the card (BackgroundEffect below).
    readonly property color cBase: Qt.rgba(0.07, 0.08, 0.10, 0.88)   // 0.80 tried 2026-11-30: text less crisp
    function iniValue(text, section, key) {
        const start = text.indexOf("[" + section + "]\n");
        if (start < 0) return "";
        const body = text.slice(start + section.length + 3).split(/\n\[/)[0];
        const m = new RegExp("^" + key + "=(.*)$", "m").exec(body);
        return m ? m[1].trim() : "";
    }
    function rgbOf(v, alpha) {
        const c = (v || "").split(",").map(Number);
        return c.length >= 3 && c.every(n => !isNaN(n)) ? Qt.rgba(c[0] / 255, c[1] / 255, c[2] / 255, alpha) : null;
    }
    function applyScheme(text) {
        cAccent = rgbOf(iniValue(text, "General", "AccentColor"), 1)
               || rgbOf(iniValue(text, "Colors:Selection", "BackgroundNormal"), 1) || "#3DAEE9";
        cFg = rgbOf(iniValue(text, "Colors:View", "ForegroundNormal"), 1) || "#FCFCFC";
        cMuted = rgbOf(iniValue(text, "Colors:View", "ForegroundInactive"), 0.7) || Qt.rgba(0.63, 0.66, 0.69, 0.7);
        cRec = rgbOf(iniValue(text, "Colors:View", "ForegroundNegative"), 1) || "#DA4453";
    }

    // Each mode tints the card: border, glow, highlight, chip. Apps keep the
    // Plasma accent; the others get their own so you can tell at a glance.
    readonly property color cMode: listening ? cRec
                                 : mode === "claude" ? "#D97757"
                                 : mode === "calc" ? "#3CC6B5"
                                 : mode === "run" ? "#5BC97A"
                                 : mode === "emoji" ? "#F5C542"
                                 : mode === "windows" ? "#8AA4FF"
                                 : mode === "sessions" ? "#C08457"
                                 : mode === "files" ? "#E58FD0" : cAccent
    // ---- shape: the card is a parallelogram leaning like "/" ------------------
    // slant = horizontal shift per pixel of height (0.1 ≈ 5.7°); 0 = a plain
    // rectangle. The search row sits square on the axis (slantRef: its centre
    // in card coordinates); everything below steps left along the lean.
    // It leans harder while opening and straightens as it lands (card states).
    readonly property real slantRest: 0.1
    readonly property real slantMax: 0.3      // the most it ever leans; sizes the paddings
    property real slant: slantRest
    readonly property real slantRef: 39
    // SVG path of a parallelogram with rounded corners: top edge from (xl, t),
    // `w` wide, `h` tall, the bottom edge shifted left by k*h. rl, if given,
    // is the radius of the two left corners (0: square, for the peek drawer).
    function paraPath(xl, t, w, h, k, r, rl) {
        const d = k * h;
        const P = [[xl, t], [xl + w, t], [xl + w - d, t + h], [xl - d, t + h]];
        const cap = v => Math.max(0, Math.min(v, h / 2, w / 2));
        r = cap(r);
        const R = [rl === undefined ? r : cap(rl), r, r, rl === undefined ? r : cap(rl)];
        const toward = (a, b, rr) => {
            const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy) || 1;
            return [a[0] + dx / len * rr, a[1] + dy / len * rr];
        };
        let s = "";
        for (let i = 0; i < 4; i++) {
            const cur = P[i], a = toward(cur, P[(i + 3) % 4], R[i]), b = toward(cur, P[(i + 1) % 4], R[i]);
            s += (i ? " L " : "M ") + a[0] + " " + a[1] + " Q " + cur[0] + " " + cur[1] + " " + b[0] + " " + b[1];
        }
        return s + " Z";
    }
    // the same parallelogram moved in by `dd` on every side (negative: out)
    function paraInset(xl, t, w, h, k, r, dd) {
        const s = Math.sqrt(1 + k * k);
        return paraPath(xl - k * dd + dd * s, t + dd, w - 2 * dd * s, h - 2 * dd, k, r - dd);
    }

    property color cTint: cMode                 // cMode, cross-faded
    Behavior on cTint { ColorAnimation { duration: root.mo.effectSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectSlow.c } }
    function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }

    // ---- style: "fresh" (default since 2.19.0) or "classic" (the look before) --
    // Fresh: lit glass edge, mode-tinted wash, soft drop shadow, calmer footer.
    // Grain was tried and dropped (it made text harder to read), as was a more
    // see-through card (0.80: text less crisp); both styles use cBase at 0.88.
    // AGENT_LAUNCHER_STYLE=classic starts with the old look; IPC `style fresh|classic` flips it.
    property bool fresh: Quickshell.env("AGENT_LAUNCHER_STYLE") !== "classic"
    // Entrance: "slide" (the default) comes in from the screen's right edge to
    // the centre and leaves the same way; "drop" glides down-left into place
    // (before 2.28). AGENT_LAUNCHER_ENTRY=drop, or IPC `entry slide|drop`.
    property string entry: Quickshell.env("AGENT_LAUNCHER_ENTRY") === "drop" ? "drop" : "slide"
    readonly property bool slideIn: entry === "slide"

    // UI font: the first of these that is installed (Inter: pacman -S inter-font).
    // Fresh prefers Adwaita Sans (Inter-derived, ships with GNOME/libadwaita) next.
    readonly property string uiFont: {
        const have = Qt.fontFamilies();
        const order = fresh ? ["Inter Variable", "Inter", "Adwaita Sans", "Geist", "Fira Sans"]
                            : ["Inter Variable", "Inter", "Geist", "Fira Sans"];
        for (const f of order)
            if (have.indexOf(f) >= 0) return f;
        return "";
    }
    readonly property string glyphFont: "MesloLGL Nerd Font Propo"
    readonly property string emojiFont: "Noto Color Emoji"

    // ---- motion tokens ------------------------------------------------------
    // UI animations take their timing from these instead of numbers of their
    // own, structured after Material 3 Expressive (as Caelestia's Anim is). Each token is
    // a duration (d, ms) and a cubic Bézier (c) together; set both from the same
    // token, never one half alone.
    //   spatial  moving, popping in: springy, overshoots a little
    //   smooth   moving where a bounce would look wrong (heights, a resize): decelerates
    //   effect   opacity and colour: never overshoots (a fade that overshoots flickers)
    //   exit     leaving: accelerates away
    // The spatial curves are the launcher's own, springier than M3's (whose
    // default/slow overshoot only 1-2% and flattened the card's landing and the
    // lean): peaks of 13% (fast: chips, icons), 7% (default: moves) and 11%
    // (slow: the lean straightening), matching what was tuned by hand before.
    // Durations scale with AGENT_LAUNCHER_MOTION_SPEED (e.g. 0.8 quicker, 1.5
    // slower; "plasma" follows Plasma's AnimationDurationFactor). Not Plasma's by
    // default: it's often turned way down for snappy windows (0.25 here), which
    // would cut the launcher's springs to a flicker.
    // Hand-timed on purpose: the robot, the mode glyph's tricks, the icon
    // wiggle, the card shake, the calculator pop, the shine, bobs, blinks,
    // pulses, the skeleton, the mic bars, the door (the card resizes on its
    // timing), the fling and the sparks.
    readonly property string speedEnv: Quickshell.env("AGENT_LAUNCHER_MOTION_SPEED") || ""
    property real speed: speedEnv && speedEnv !== "plasma" && Number(speedEnv) > 0 ? Number(speedEnv) : 1
    readonly property var mo: {
        const t = (ms, c) => ({ d: Math.max(1, Math.round(ms * speed)), c: c.concat([1, 1]) });
        const decel = [0.05, 0.7, 0.1, 1.0];
        return {
            spatialFast:    t(220, [0.34, 1.66, 0.60, 1.00]),
            spatialDefault: t(320, [0.20, 1.46, 0.60, 1.00]),
            spatialSlow:    t(420, [0.34, 1.60, 0.60, 1.00]),
            smoothFast:     t(120, decel),
            smoothDefault:  t(200, decel),
            smoothSlow:     t(320, decel),
            effectFast:     t(120, [0.31, 0.94, 0.34, 1.00]),
            effectDefault:  t(180, [0.34, 0.80, 0.34, 1.00]),
            effectSlow:     t(260, [0.34, 0.88, 0.34, 1.00]),
            exitFast:       t(130, [0.3, 0, 0.8, 0.15]),
            exitDefault:    t(190, [0.3, 0, 0.8, 0.15]),
            // the slide entrance crosses half the screen: longer, a small settle
            slideIn:        t(460, [0.16, 1.06, 0.30, 1.00]),
            slideOut:       t(240, [0.45, 0, 0.85, 0.30])
        };
    }

    // Colors, and motion off when Plasma's animation speed is set to instant.
    property bool motion: true
    FileView {
        path: root.home + "/.config/kdeglobals"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const t = text();
            const m = /^AnimationDurationFactor=([\d.]+)/m.exec(t);
            root.motion = !m || Number(m[1]) > 0;
            if (root.speedEnv === "plasma") root.speed = m && Number(m[1]) > 0 ? Number(m[1]) : 1;
            root.applyScheme(t);
        }
    }

    // agent-kit's version, shown in the footer: install.sh writes VERSION next to
    // this file from CHANGELOG.md's newest heading
    property string kitVersion: ""
    FileView {
        path: String(Qt.resolvedUrl("VERSION")).replace(/^file:\/\//, "")
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.kitVersion = text().trim()
    }

    FileView {
        id: historyFile
        path: root.home + "/.local/state/agent-kit/launcher-history.json"
        printErrors: false
        onLoaded: { try { root.history = JSON.parse(text()) || {}; } catch (e) { root.history = {}; } }
    }

    // ---- follow the display ---------------------------------------------------
    // When the only display disappears (the TV turns off at sleep), Qt puts
    // windows on a nameless placeholder screen. When the TV comes back
    // Quickshell keeps the old layer surface, which is no longer on any output,
    // so Meta+Space shows nothing. On every screens change, wait for the list
    // to settle, then destroy the surface and create it again on a real screen.
    function realScreen() {
        const s = Quickshell.screens;
        for (let i = 0; i < s.length; i++) if (s[i] && s[i].name) return s[i];
        return null;
    }
    // Quickshell also reports a screens change right after startup, so this ran
    // while a just-started launcher was already open (Meta+Space starts the
    // service and opens it at once) and closed it under you. When it's open,
    // the window is evidently on a working screen: wait until it closes.
    property bool rehomePending: false
    function rehome() {
        const s = root.realScreen();
        if (!s) return;                    // still no display: wait for the next change
        if (root.shown) { rehomePending = true; return; }
        rehomePending = false;
        win.visible = false;
        win.screen = s;
        win.visible = true;
        root.rehomes++;
    }
    property int rehomes: 0
    // debugging/tests: the window's layer, the card's visibility and what's blurred
    function winState() {
        const st = blurStrips.instances;
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9, on = 0;
        for (const r of st) {
            if (r.on) on++;
            x0 = Math.min(x0, r.x); y0 = Math.min(y0, r.y);
            x1 = Math.max(x1, r.x + r.width); y1 = Math.max(y1, r.y + r.height);
        }
        return { layer: win.WlrLayershell.layer === WlrLayer.Overlay ? "overlay" : "background",
                 opacity: Math.round(card.opacity * 1000) / 1000, cardX: card.x, cardY: card.y, glide: card.glide, slide: Math.round(card.slide * 1000) / 1000,
                 blurStripsOn: on, blurBox: [x0, y0, x1 - x0, y1 - y0], blurRegion: !!win.BackgroundEffect.blurRegion,
                 masked: !!win.mask.item };
    }
    Connections {
        target: Quickshell
        function onScreensChanged() { rehomeLater.restart(); }
    }
    Timer { id: rehomeLater; interval: 1500; onTriggered: root.rehome() }

    // ---- open / close -------------------------------------------------------
    IpcHandler {
        target: "launcher"
        function toggle(): void { root.shown ? root.hide() : root.show(""); }
        function open(text: string): void { root.show(text); }
        function close(): void { root.hide(); }
        // open and start listening (agent-launcher voice)
        function voice(): void { if (!root.shown) root.show(""); if (!root.listening) root.toggleVoice(); }
        // debugging/tests: what a transcript would turn into
        function hear(text: string): string { return root.voiceQuery(text); }
        // debugging/tests: what a transcript would open by itself (nothing is launched)
        function wouldOpen(text: string): string {
            const q = root.voiceQuery(text);
            root.setQuery(q); root.refresh();
            const i = root.splitPrefix(q)[0] ? -1 : root.voicePick(/^(?:open|launch|start)\s/i.test(text));
            return JSON.stringify({ query: q, opens: i >= 0 ? root.results[i].title : null,
                                    top: root.results.slice(0, 2).map(r => r.title + " [" + Math.round(r.match || 0) + "]") });
        }
        // debugging/tests: set the query the way typing does
        function type(text: string): void { root.setQuery(text); }
        // style comparison: "fresh" or "classic"
        function style(name: string): string { root.fresh = name === "fresh"; return root.fresh ? "fresh" : "classic"; }
        // entrance comparison: "slide" (from the right edge) or "drop"
        function entry(name: string): string { root.entry = name === "slide" ? "slide" : "drop"; return root.entry; }
        // debugging/tests: show (or end) the waiting-for-Claude state without asking anything
        function thinkDemo(on: bool): void {
            if (askProc.running) return;      // a real question is in flight
            root.answer = ""; root.answerErr = "";
            root.answerFor = on ? (root.arg || "demo") : "";
            root.answering = on;
        }
        function state(): string {
            return JSON.stringify({ shown: root.shown, query: root.query, input: input.text, prefix: root.prefix,
                                    calc: root.calcOut, results: root.results.map(r => r.title),
                                    mode: root.mode, sel: root.sel, version: root.kitVersion, font: root.uiFont, style: root.fresh ? "fresh" : "classic", motionSpeed: root.motion ? root.speed : 0,
                                    peek: root.peek ? { kind: root.peek.kind, key: root.peek.key, thumb: root.peek.thumb || "",
                                                        unreadable: !!root.peek.unreadable } : null,
                                    peekVisible: root.peekVisible, peekSrc: peekImg.src, peekInfo: root.peekInfo(root.peek),
                                    win: root.winState(),
                                    answer: { text: root.answer, busy: root.answering, err: root.answerErr },
                                    voice: { has: root.hasVoice, listening: root.listening, vox: root.voxState, note: root.voiceNote } });
        }
        // debugging/tests: which screen the window is on, and how often it was recreated
        function screens(): string {
            return JSON.stringify({ screens: Quickshell.screens.map(s => s ? s.name : null),
                                    win: win.screen ? win.screen.name : null, visible: win.visible,
                                    rehomes: root.rehomes });
        }
        // debugging/tests: recreate the window now, as after a display change
        function rehome(): void { root.rehome(); }
        // debugging/tests: play the launch sparkles / the "nope" shake without running anything
        function sparkle(): void { card.celebrate(); }
        // debugging/tests: press Enter (shift: Shift+Enter) on the selected row
        function enter(shift: bool): void { root.activate(root.sel, shift); }
        function nope(): void { card.nope(); }
        // debugging/tests: rank `text` without showing anything
        function rank(text: string): string {
            const t0 = Date.now();
            root.query = text; root.refresh();
            return JSON.stringify({ ms: Date.now() - t0,
                results: root.results.map(r => r.title + " [" + Math.round(r.rank || 0) + "]") });
        }
    }

    Process {
        id: usage
        // The launch history Kickoff's "frequently used" reads. Only Plasma's
        // own launchers (taskbar, Kickoff, KRunner) record into it, not kstart,
        // so activate() records launches from here too (recordLaunch).
        // Ranked from the individual launch events, each worth half as much
        // per 7 days old, rather than KDE's cached scores: those only decay
        // when that app is launched again, so an app you stopped using kept
        // its old score indefinitely and recent habits barely moved the list.
        command: ["sqlite3", "-readonly", "-separator", "\t",
                  root.home + "/.local/share/kactivitymanagerd/resources/database",
                  "select substr(targettedResource, 14), start from ResourceEvent " +
                  "where targettedResource like 'applications:%' and start > strftime('%s', 'now', '-90 days')"]
        stdout: StdioCollector {
            onStreamFinished: {
                const u = {}, now = Date.now() / 1000;
                for (const line of this.text.split("\n")) {
                    const [res, t] = line.split("\t");
                    if (!res) continue;
                    const id = res.replace(/\.desktop$/, "");
                    const days = Math.max(0, (now - (Number(t) || now)) / 86400);
                    u[id] = (u[id] || 0) + Math.pow(0.5, days / 7);
                }
                root.kdeUsage = u;
                if (root.shown) root.refresh();
            }
        }
    }

    // Recent files and folders: the same KDE activity history (files opened
    // through Dolphin, Gwenview, Spectacle, KIO file dialogs...), newest
    // first, only paths that still exist. Read fresh each time the launcher opens.
    property var recentFiles: []    // [{ path, dir, score, t }]
    Process {
        id: filesProc
        command: ["sh", "-c",
                  "sqlite3 -readonly -separator '\t' \"$1\" \"select targettedResource, max(cachedScore), max(lastUpdate) " +
                  "from ResourceScoreCache where targettedResource like '/%' group by 1 order by 3 desc limit 300\" | " +
                  "while IFS='\t' read -r p s t; do " +
                  "if [ -d \"$p\" ]; then printf 'd\\t%s\\t%s\\t%s\\n' \"$p\" \"$s\" \"$t\"; " +
                  "elif [ -e \"$p\" ]; then printf 'f\\t%s\\t%s\\t%s\\n' \"$p\" \"$s\" \"$t\"; fi; done",
                  "sh", root.home + "/.local/share/kactivitymanagerd/resources/database"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [];
                for (const line of this.text.split("\n")) {
                    const [kind, path, sc, t] = line.split("\t");
                    if (path) out.push({ path: path, dir: kind === "d", score: Number(sc) || 0, t: Number(t) || 0 });
                }
                root.recentFiles = out;
                if (root.shown && root.arg) root.refresh();
            }
        }
    }

    // Every file and folder under ~ by name, for search (see fileRows in
    // refresh). fd skips hidden and git-ignored paths; Wine prefixes and game
    // installs are skipped too (thousands of DLLs nobody searches for).
    // Read in the background when the launcher opens, at most once a minute
    // (~10 ms for ~1k paths); matching happens in memory as you type.
    property var fileIndex: []      // [{ path, name, nl (lowercase name), dir, depth }]
    property real fileIndexAt: 0
    readonly property var indexSkip: ["Faugus", "Games", "drive_c", "pfx", "node_modules", "__pycache__", "steamapps"]
    Process {
        id: indexProc
        command: ["sh", "-c", "for t in d f; do fd . \"$HOME\" -t \"$t\" --max-depth 8 \"$@\" | sed \"s/^/$t\\t/\"; done",
                  "sh"].concat([].concat(...root.indexSkip.map(x => ["-E", x])))
        stdout: StdioCollector {
            onStreamFinished: {
                const out = [], base = root.home.split("/").length;
                for (const line of this.text.split("\n")) {
                    if (line.length < 3) continue;
                    const path = line.slice(2).replace(/\/$/, "");
                    const name = path.split("/").pop();
                    out.push({ path: path, name: name, nl: name.toLowerCase(), dir: line[0] === "d",
                               depth: path.split("/").length - base });
                }
                root.fileIndex = out;
                root.fileIndexAt = Date.now();
                if (root.shown && root.arg.length >= 3 && root.mode === "apps") root.refresh();
            }
        }
    }
    // every letter of q appears in t in order: a cheap filter before score()
    function subseq(q, t) {
        let i = 0;
        for (let j = 0; j < t.length && i < q.length; j++) if (t[j] === q[i]) i++;
        return i === q.length;
    }

    // ---- files: walk folders by typing a path --------------------------------
    // A query starting with ~/ or / lists that folder, filtered by what follows
    // the last slash. Enter, a click or Tab goes into the selected folder (Tab
    // on a file fills in its name); Shift+Tab, Backspace after a slash or the
    // mouse's Back button goes up a level; Shift+Enter opens it in Dolphin. Each move
    // slides like a mode switch. Listings are cached until the launcher closes.
    property var dirCache: ({})     // real path -> [{ name, dir, t }], { missing: true } or { unreadable: true }
    property string dirWant: ""     // the folder the current query wants listed
    property var pendingNav: null   // { q, dir }: slide there once its listing is in
    property string pathSelect: ""  // after going up, select the folder we came from
    function splitPath(q) { const i = q.lastIndexOf("/"); return [q.slice(0, i + 1), q.slice(i + 1)]; }
    function realDir(typed) {
        const p = typed.startsWith("~") ? home + typed.slice(1) : typed;
        return p.length > 1 ? p.replace(/\/+$/, "") : p;
    }
    function listDir(d) {
        dirWant = d;
        if (dirCache[d] || dirProc.running) return;   // dirProc's onExited picks up the newest dirWant
        dirProc.dir = d;
        dirProc.command = ["sh", "-c", "[ -d \"$1\" ] || { echo MISSING; exit 0; }; [ -r \"$1\" ] && [ -x \"$1\" ] || { echo UNREADABLE; exit 0; }; " +
                           "find \"$1\" -mindepth 1 -maxdepth 1 -printf '%Y\\t%T@\\t%f\\n'", "sh", d];
        dirProc.running = true;
    }
    Process {
        id: dirProc
        property string dir: ""
        stdout: StdioCollector { onStreamFinished: root.dirListed(dirProc.dir, this.text) }
        // the query moved on to another folder while this one was read
        onExited: if (root.dirWant && !root.dirCache[root.dirWant]) root.listDir(root.dirWant)
    }
    function dirListed(dir, text) {
        const ents = [];
        // plain indexing: destructuring here mixed up the fields (QML engine quirk)
        for (const line of text.split("\n")) {
            const f = line.split("\t");
            if (f.length < 3 || !f[2]) continue;
            ents.push({ name: String(f.slice(2).join("\t")), dir: f[0] === "d", t: Number(f[1]) || 0 });
        }
        const c = Object.assign({}, dirCache);
        c[dir] = text.startsWith("MISSING") ? { missing: true } : text.startsWith("UNREADABLE") ? { unreadable: true } : ents;
        dirCache = c;
        const nav = pendingNav;
        if (nav && realDir(splitPath(nav.q)[0]) === dir) { pendingNav = null; goQuery(nav.q, nav.dir); }
        if (shown && mode === "files") Qt.callLater(refresh);
    }
    function pathResults() {
        const [typed, seg] = splitPath(query), d = realDir(typed);
        const ents = dirCache[d];
        if (!ents) { listDir(d); return [{ title: "Reading " + typed + "…", sub: "Files", glyph: "\u{F024B}" }]; }
        if (ents.missing) return [{ title: "No folder " + typed, sub: "Files", glyph: "\u{F0256}" }];
        if (ents.unreadable) return [{ title: "Can't read " + typed, sub: "Files · no permission", glyph: "\u{F033E}" }];
        const q = seg.toLowerCase(), hidden = seg.startsWith(".");
        let out = [];
        for (const e of ents) {
            if (!hidden && e.name.startsWith(".")) continue;
            const m = q ? score(q, e.name) : 1;
            if (m <= 0) continue;
            const it = fileItem({ path: (d === "/" ? "" : d) + "/" + e.name, dir: e.dir, score: 0, t: e.t }, m);
            it.sub = e.dir ? "Folder" : "File · " + ago(e.t * 1000);
            out.push(it);
        }
        if (q && out.some(r => r.match >= 55)) out = out.filter(r => r.match >= 40);
        out.sort((a, b) => (q ? b.match - a.match : 0) || (b.dir - a.dir)
                           || a.title.localeCompare(b.title, undefined, { sensitivity: "base", numeric: true }));
        out = out.slice(0, 400);
        if (pathSelect) {
            const i = out.findIndex(r => r.title === pathSelect);
            pathSelect = "";
            if (i >= 0) Qt.callLater(() => selectRow(i));
        }
        if (!out.length) return [{ title: q ? "Nothing like that in " + typed : typed + " is empty", sub: "Files", glyph: "\u{F024B}" }];
        return out;
    }
    // Tab: into the selected folder, or fill in the selected file's name
    function pathInto() {
        const it = results[sel];
        if (!it || !it.file) { card.nope(); return; }
        const typed = splitPath(query)[0];
        if (it.dir) navTo(typed + it.title + "/", 1);
        else setQuery(typed + it.title);
    }
    // Shift+Tab / Backspace after a slash: up one folder, the one we left selected
    function pathUp() {
        const typed = splitPath(query)[0];
        const d = realDir(typed);
        if (d === "/") { card.nope(); return; }
        const parent = d.slice(0, d.lastIndexOf("/")) || "/";
        const shown = typed === "~/" ? parent : typed.slice(0, typed.slice(0, -1).lastIndexOf("/") + 1) || "/";
        pathSelect = d.split("/").pop();
        navTo(shown.endsWith("/") ? shown : shown + "/", -1);
    }
    function navTo(q, dir) {
        const d = realDir(splitPath(q)[0]);
        if (dirCache[d] || !motion) { goQuery(q, dir); return; }
        pendingNav = { q: q, dir: dir };
        listDir(d);
    }

    // ---- peek: a preview of the selected file or folder ------------------------
    // Beside the card, at its slant: an image or a PDF's first page or a
    // video frame, a text file's first lines, a folder's contents, or just
    // the details. bin/launcher-peek describes the file (JSON); it runs a
    // moment after the selection settles, one at a time, newest wins.
    // Also a Claude session (its last prompt and reply) and an app (its recent
    // files: Tab into the list, Enter opens one in that app). An app only
    // peeks once you've typed or moved the selection, so opening the launcher
    // doesn't throw the top app's files at you every time.
    property var peek: null             // launcher-peek's answer, plus .key (the request) and .path (the file, if any)
    property string peekWant: ""
    function peekReq(it) {
        if (!it) return null;
        if (it.file) return { key: "f:" + it.file, file: it.file, args: [it.file] };
        if (it.sessionId) return { key: "s:" + it.sessionId, args: ["--session", it.sessionId] };
        if (it.weather) return weather && weather.kind === "weather" ? { key: "w:" + weather.t, data: weather } : null;
        if (it.entry && (arg || sel > 0))
            return { key: "a:" + it.entry.id, args: ["--app", it.entry.id, (it.entry.command || [""])[0] || ""] };
        return null;
    }
    readonly property var peekItem: shown && !answerShown && !listening && peekReq(results[sel]) ? results[sel] : null
    // stays out while you move from file to file (old preview until the new one lands)
    readonly property bool peekVisible: !!peekItem && !!peek && peek.kind !== "missing" && peek.kind !== "none"
    onPeekItemChanged: { drawerSel = -1; peekDelay.restart(); }
    Timer { id: peekDelay; interval: 90; onTriggered: root.loadPeek() }
    function loadPeek() {
        const r = peekReq(peekItem);
        const p = r ? r.key : "";
        peekWant = p;
        if (!p || (peek && peek.key === p)) return;
        if (r.data) { root.peek = Object.assign({ key: p, path: "" }, r.data); return; }   // already have it
        if (peekProc.running) return;
        peekProc.key = p;
        peekProc.file = r.file || "";
        peekProc.command = [bin + "/launcher-peek"].concat(r.args);
        peekProc.running = true;
    }
    // the app drawer's own selection: -1 = not in the drawer (Tab goes in)
    property int drawerSel: -1
    readonly property bool inDrawer: drawerSel >= 0 && peekVisible && !!peek && peek.kind === "app"
    function openRecent(i) {
        const it = peekItem, f = peek && peek.files ? peek.files[i] : null;
        if (!it || !it.entry || !f) { card.nope(); return; }
        Quickshell.execDetached(["kstart", "--application", it.entry.id, "--url", fileUrl(f[0])]);
        recordLaunch(it.entry.id);
        launchOut(false, true);
    }
    Process {
        id: peekProc
        property string key: ""       // the request (peekReq's key)
        property string file: ""      // the real path, for file requests
        stdout: StdioCollector {
            onStreamFinished: {
                let d;
                try { d = JSON.parse(this.text); } catch (e) {}
                // no answer (crashed, timed out): hide the drawer rather than keep the old preview
                if (!d || typeof d !== "object") d = { kind: "none" };
                d.key = peekProc.key;
                d.path = peekProc.file;
                root.peek = d;
            }
        }
        // only rerun when the selection moved on while this ran; comparing with the
        // answer instead respawned a failing request thousands of times a second
        onExited: if (root.peekWant && root.peekWant !== peekProc.key) root.loadPeek()
    }
    function fileUrl(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F"); }
    function humanSize(b) {
        const u = ["B", "KB", "MB", "GB", "TB"];
        let i = 0;
        while (b >= 1024 && i < u.length - 1) { b /= 1024; i++; }
        return (i && b < 10 ? b.toFixed(1) : Math.round(b)) + " " + u[i];
    }
    function peekInfo(d) {
        if (!d) return "";
        if (d.kind === "session") return tilde(d.cwd || "") + " · " + ago(d.t * 1000);
        if (d.kind === "weather") return "Open-Meteo · " + (d.stale ? "offline, from " : "updated ") + ago(d.t * 1000) + " · \u21B5 full forecast";
        if (d.kind === "app") return inDrawer ? "\u21B5 open in " + (peekItem ? peekItem.title : "the app") + " · esc back"
                                              : d.files.length + (d.files.length === 1 ? " recent file" : " recent files") + " · Tab to pick";
        if (d.kind === "dir" && d.unreadable) return "Can't read · no permission";
        if (d.kind === "dir") return d.count + (d.count === 1 ? " item" : " items") + " · " + ago(d.t * 1000);
        const ext = (d.path.match(/\.([^./]+)$/) || ["", ""])[1].toUpperCase();
        const what = d.kind === "image" ? (ext || "Image") + " image" : d.kind === "pdf" ? "PDF"
                   : d.kind === "video" ? (ext || "Video") + " video" : ext ? ext + " file" : d.kind === "text" ? "Text" : "File";
        return what + " · " + humanSize(d.size) + " · " + ago(d.t * 1000);
    }

    // ---- whimsy -------------------------------------------------------------
    property bool launched: false   // closing because something ran: swoosh up
    property bool copied: false     // calc result copied: say so before closing
    property string greeting: ""
    function pickGreeting() {
        const h = new Date().getHours();
        const hello = h < 5 ? "Up late? \u263E  What'll it be?"
                    : h < 12 ? "Morning! \u2600  What are we opening?"
                    : h < 18 ? "Afternoon \u2726  Where to?"
                    : "Evening \u2726  What'll it be?";
        const tips = ["Try  = 3 ft to cm", "Try  ? why is the sky blue", "> htop  runs it in a terminal",
                      "Type  sleep  to tuck the PC in", "Ctrl+J / Ctrl+K to hop around",
                      ": party  finds an emoji",
                      "w  jumps to an open window", "c  picks up a Claude session",
                      "\u2190 \u2192  flip through the modes",
                      "~/  walks your folders, Tab goes in"];
        if (lightNames.length) tips.push("Try  lights purple");
        if (hasVoice) tips.push("Alt+Z, then just say it");
        return Math.random() < 0.5 ? hello : "\u2726  " + tips[Math.floor(Math.random() * tips.length)];
    }
    // Something ran: sparkles from its icon, a keyboard ripple, then close.
    // copy: say "Copied" and linger a moment; ripple: false for lights
    // commands (rgb-cues would restore the old colors after its ripple);
    // emoji: the confetti is made of that emoji.
    function launchOut(copy, ripple, emoji) {
        launched = true;
        copied = !!copy;
        if (ripple !== false)
            Quickshell.execDetached([home + "/.local/bin/rgb-cue", "launch", String(cMode)]);
        card.celebrate(emoji || "");
        closeLater.interval = !motion ? 1 : copy ? 420 : 170;
        closeLater.restart();
    }
    Timer { id: closeLater; onTriggered: root.hide() }

    // The mode prefix (? = > : "w " or "c ") switches the mode but isn't shown in
    // the box: it lives in `prefix`, the box holds only what follows, and
    // `query` is the two together, so everything else still sees "? text".
    // Backspace in an empty box drops the prefix (back to apps).
    readonly property var prefixes: ["?", "=", ">", ":", "w ", "c "]
    // Left/Right in an empty box step through the modes in this order.
    readonly property var modeCycle: ["", ">", "w ", "c ", "?", "=", ":"]
    // Sliding doors: the card's content is snapshotted, the mode switches
    // underneath, then the snapshot slides out one side while the live new
    // mode slides in from the other, both clipped to the card's outline.
    readonly property int modeIndex: Math.max(0, modeCycle.indexOf(prefix))
    function cycleMode(step) {
        const n = modeCycle.length;
        goMode((modeIndex + step + n) % n, step);
    }
    // to mode `i` of modeCycle; dir 1 = the new mode comes in from the right
    function goMode(i, dir) { goQuery(modeCycle[i], dir); }
    // slide to any query (a mode, or a folder in Files)
    function goQuery(q, dir) {
        if (shown) sfx(dir > 0 ? sndWhooshR : sndWhooshL);
        if (!motion || !shown) { setQuery(q); return; }
        // a press mid-slide lands the pending one at once, then slides on from there
        if (doorWait.running) { doorWait.stop(); setQuery(doorQuery); }
        doorAnim.stop();
        doorStep = dir;
        doorQuery = q;
        snap.width = pane.width;
        snap.height = pane.height;
        snap.scheduleUpdate();
        doorWait.restart();     // let the snapshot render before the content changes
    }
    property int doorStep: 1
    property string doorQuery: ""
    property real doorT: 0      // 0 old mode in place .. 1 new mode in place
    readonly property bool doorOpen: doorAnim.running
    FrameAnimation {
        id: doorWait
        // the door starts first, so the card's resize (list height) runs on the door's timing
        onTriggered: if (currentFrame >= 2) { stop(); doorAnim.restart(); root.setQuery(root.doorQuery); }
    }
    NumberAnimation {
        id: doorAnim
        target: root; property: "doorT"; from: 0; to: 1
        duration: 420; easing.type: Easing.OutQuart
    }
    property string prefix: ""
    function splitPrefix(q) {
        for (const pf of prefixes)
            if (q.startsWith(pf)) return [pf, q.slice(pf.length).replace(/^\s+/, "")];
        return ["", q];
    }
    // set the whole query, e.g. "? why" or "firefox"
    function setQuery(q) {
        const [pf, rest] = splitPrefix(q || "");
        prefix = pf;
        input.text = rest;
        input.cursorPosition = rest.length;
        query = pf + rest;
    }
    // the box was edited: a prefix typed at the start of an apps search is taken out
    function edited(text) {
        if (!prefix) {
            const [pf, rest] = splitPrefix(text);
            if (pf) {
                prefix = pf;
                input.text = rest;
                input.cursorPosition = rest.length;
                text = rest;
            }
        }
        query = prefix + text;
    }
    readonly property string modePlaceholder: ({
        claude: "Ask anything…   Enter for a quick answer",
        calc: "Calculate or convert…   3 ft to cm",
        run: "Command to run in kitty…",
        emoji: "Find an emoji…   party, heart, thumbs",
        windows: "Switch to a window…",
        sessions: "Resume a Claude Code session…"
    })[mode] || ""

    function show(text) {
        if (!shown) { dndProc.running = true; sfx(sndOpen); }
        // Self-heal: if the surface came up hidden or screenless (seen once
        // after a restart raced Quickshell's own config reload), opening
        // would mark the launcher shown with nothing on screen, and every
        // Meta+Space after that "opened" an invisible card.
        if (!win.visible || !win.screen) {
            const s = realScreen();
            if (!s) return;
            win.screen = s;
            win.visible = true;
            rehomes++;
        }
        closeLater.stop();
        clearAnswer();
        powerArmed = "";
        launched = false;
        copied = false;
        greeting = pickGreeting();
        usage.running = true;
        filesProc.running = true;
        if (Date.now() - fileIndexAt > 60000 && !indexProc.running) indexProc.running = true;
        dirCache = ({});
        pendingNav = null;
        winProc.running = true;
        gamesProc.running = true;
        setQuery(text);
        sel = 0;
        selFresh = true;
        keyboardTakes();
        refresh();
        shown = true;
    }
    // Hover selects a row only after the pointer has really moved. Qt also
    // sends "entered" when a row slides under a pointer that's sitting
    // still (the list reshuffles as you type), which silently moved the
    // selection to whatever row ended up under it, and Enter ran that.
    // Opening the launcher and every key press hand control back to the
    // keyboard until the mouse moves again.
    property bool pointerArmed: false
    property var pointerAt: null        // scene position of the last hover event
    function pointerMoved(item, mx, my) {
        const p = item.mapToItem(null, mx, my);
        if (pointerAt && Math.hypot(p.x - pointerAt.x, p.y - pointerAt.y) >= 2) pointerArmed = true;
        pointerAt = p;
        return pointerArmed;
    }
    function keyboardTakes() { pointerArmed = false; pointerAt = null; }

    function hide() {
        if (shown) sfx(sndClose);
        if (listening) cancelVoice();
        stopAnswer();
        voiceNote = "";
        shown = false;
        if (rehomePending) rehomeLater.restart();   // after the close animation
    }

    // ---- voice (Alt+Z) ------------------------------------------------------
    // Records through the voice add-on's Voxtype daemon, which writes the
    // transcript to a file instead of typing it, then puts it in the search
    // box (mapped: "ask Claude …" -> "? …", "what's 12 times 3" -> "= 12 * 3",
    // "open firefox" -> "firefox"). A clearly named app opens by itself (see
    // voicePick); everything else waits for Enter. Typing a prefix first
    // ("?", "=", ">") and then speaking keeps that prefix.
    readonly property string voxtype: home + "/.local/bin/voxtype"
    readonly property string voiceFile: rt + "/agent-kit/launcher-voice.txt"
    property bool hasVoice: false
    property bool listening: false      // a recording started here is in progress
    property string voxState: "idle"    // Voxtype's own state: idle/recording/transcribing
    property string voicePrefix: ""
    property string voiceNote: ""       // "Nothing heard", errors; shown in the chip

    Process {
        running: true
        command: ["test", "-x", root.voxtype]
        onExited: (code) => root.hasVoice = code === 0
    }

    FileView {
        path: root.rt + "/voxtype/state"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.voxState = text().trim() || "idle"
    }
    onVoxStateChanged: if (listening && voxState === "idle") { voicePoll.tries = 0; voicePoll.start(); }

    FileView {
        id: voiceView
        path: root.voiceFile
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: root.takeVoice(text())
    }
    // The transcript can land just before or after Voxtype goes idle, and a
    // file that didn't exist at startup isn't watched, so poll briefly too.
    Timer {
        id: voicePoll
        property int tries: 0
        interval: 100
        repeat: true
        onTriggered: {
            if (!root.listening) { stop(); return; }
            voiceView.reload();
            if (++tries >= 10) { stop(); root.listening = false; root.note("Nothing heard"); root.chime("completion-partial"); }
        }
    }
    Timer { id: noteTimer; interval: 3000; onTriggered: root.voiceNote = "" }
    // A tone once the transcript is in (Voxtype itself beeps when the mic
    // opens and closes), from the Plasma sound theme; AGENT_LAUNCHER_SOUNDS=0 mutes it.
    readonly property bool sounds: Quickshell.env("AGENT_LAUNCHER_SOUNDS") !== "0"
    // ---- launcher sounds ------------------------------------------------------
    // A soft chime opening and closing, a whoosh panned the way the door slides
    // on a mode or folder change (sounds/, made by sounds/make-sounds.py).
    // Off three ways: Ctrl+M or the "Launcher sounds" row (type "sounds" or
    // "mute"), remembered in launcher-settings.json; quiet by itself while
    // Plasma's Do Not Disturb is on; AGENT_LAUNCHER_SOUNDS=0 turns all of it off.
    property bool soundOn: true
    property bool dnd: false
    readonly property bool sfxOn: sounds && soundOn && !dnd
    FileView {
        id: settingsFile
        path: root.home + "/.local/state/agent-kit/launcher-settings.json"
        printErrors: false
        onLoaded: { try { const j = JSON.parse(text()) || {}; root.soundOn = j.sounds !== false; } catch (e) {} }
    }
    function toggleSounds() {
        soundOn = !soundOn;
        settingsFile.setText(JSON.stringify({ sounds: soundOn }));
        note(soundOn ? "Sounds on \u266A" : "Sounds off");
        if (sfxOn) sndOpen.play();          // a preview when turning them on
    }
    SoundEffect { id: sndOpen; source: Qt.resolvedUrl("sounds/open.wav"); volume: 0.32 }
    SoundEffect { id: sndClose; source: Qt.resolvedUrl("sounds/close.wav"); volume: 0.28 }
    SoundEffect { id: sndWhooshL; source: Qt.resolvedUrl("sounds/whoosh-l.wav"); volume: 0.30 }
    SoundEffect { id: sndWhooshR; source: Qt.resolvedUrl("sounds/whoosh-r.wav"); volume: 0.30 }
    function sfx(e) { if (sfxOn) { e.stop(); e.play(); } }
    // Do Not Disturb: read when the launcher opens
    Process {
        id: dndProc
        command: ["busctl", "--user", "get-property", "org.freedesktop.Notifications",
                  "/org/freedesktop/Notifications", "org.freedesktop.Notifications", "Inhibited"]
        stdout: StdioCollector { onStreamFinished: root.dnd = this.text.trim() === "b true" }
    }

    function chime(name) {
        if (!sfxOn) return;
        Quickshell.execDetached(["sh", "-c", 'for d in ocean freedesktop; do f=/usr/share/sounds/$d/stereo/$1.oga; ' +
                                 '[ -e "$f" ] && exec pw-play --volume 0.6 "$f"; done', "sh", name]);
    }
    function note(t) { voiceNote = t; noteTimer.restart(); }

    Process {
        id: voxStart
        onExited: (code) => {
            if (code !== 0 && root.listening) {
                root.listening = false;
                root.note("Voice isn't running");
            }
        }
    }

    // Level bars while recording: bin/mic-level reads the mic alongside Voxtype.
    property real micLevel: 0
    Process {
        id: micProc
        running: root.shown && root.listening && root.voxState === "recording" && root.motion
        command: [root.bin + "/mic-level"]
        onRunningChanged: if (!running) root.micLevel = 0
        stdout: SplitParser { onRead: (line) => root.micLevel = Number(line) || 0 }
    }

    function voxArgs(cmd) {
        return [voxtype, "record", cmd, "--file=" + voiceFile, "--no-auto-submit", "--no-smart-auto-submit"];
    }

    function toggleVoice() {
        if (!hasVoice) { note("Needs voice/install.sh"); return; }
        if (listening) {
            if (voxState === "recording") Quickshell.execDetached(voxArgs("toggle"));
            return;                          // already transcribing: wait for it
        }
        if (voxState !== "idle") { note("Voice is busy"); return; }
        voiceNote = "";
        const p = query.trim();
        voicePrefix = ["?", "=", ">"].includes(p) ? p : "";
        listening = true;
        // Empty the file first, so an old transcript is never taken as new.
        voxStart.command = ["sh", "-c", 'mkdir -p "${1%/*}" && : >"$1" && shift && exec "$@"',
                            "sh", voiceFile].concat(voxArgs("toggle"));
        voxStart.running = true;
    }

    function cancelVoice() {
        listening = false;
        voicePoll.stop();
        Quickshell.execDetached([voxtype, "record", "cancel"]);
    }

    function takeVoice(raw) {
        const t = (raw || "").trim();
        if (!listening || !t) return;
        listening = false;
        voicePoll.stop();
        chime("completion-success");
        const q = voicePrefix ? voicePrefix + " " + (voicePrefix === "=" ? spokenMath(t) : t) : voiceQuery(t);
        setQuery(q);
        // "open firefox" / "firefox": open it, after a beat to show what was heard
        if (!voicePrefix && !splitPrefix(q)[0]) {
            voiceAuto = { query: q, verb: /^(?:open|launch|start)\s/i.test(t) };
            voiceGo.restart();
        }
    }

    // Spoken app names open without Enter, but only apps (never system
    // actions like sleep or shut down), and only on a clear match: with
    // "open/launch/start" a word-start match is enough; a bare name must
    // match from the start of the app's name with no close runner-up.
    property var voiceAuto: null
    function voicePick(verb) {
        const r = results[0], r2 = results[1];
        if (!r || !r.entry) return -1;
        if (verb) return r.match >= 55 ? 0 : -1;
        if (r.match < 80) return -1;
        if (r2 && r2.match >= 80 && r2.rank > r.rank - 8) return -1;
        return 0;
    }
    Timer {
        id: voiceGo
        interval: 350
        onTriggered: {
            const a = root.voiceAuto;
            root.voiceAuto = null;
            if (!a || !root.shown || root.query !== a.query) return;   // a key was pressed: leave it
            const i = root.voicePick(a.verb);
            if (i >= 0) { root.sel = i; root.activate(i, false); }
        }
    }

    function voiceQuery(t) {
        let m = /^(?:hey|ok|okay|ask)\s+claude\b[,:]?\s*(.+)$/i.exec(t);
        if (m) return "? " + m[1].charAt(0).toUpperCase() + m[1].slice(1);
        const s = t.replace(/[.!?,;:]+$/, "").trim();
        m = /^(?:calculate|compute|what's|whats|what is|convert)\s+(.+)$/i.exec(s);
        if (m) return "= " + spokenMath(m[1]);
        m = /^(?:open|launch|start)\s+(?:up\s+)?(?:the\s+|a\s+|an\s+|my\s+)?(.+)$/i.exec(s);
        if (m) return m[1];
        if (/^[$€£]?\d/.test(s)) return "= " + spokenMath(s);
        return s;
    }

    // Whisper writes numbers as digits, but qalc reads "in" as inches and
    // "of" as a function, so spoken operators are turned into symbols.
    function spokenMath(s) {
        return s.replace(/[.!?]+$/, "")
            .replace(/^(?:the|a)\s+/i, "")
            .replace(/\bsquare root of\b/gi, "sqrt ")
            .replace(/\bto the power of\b/gi, "^")
            .replace(/\bdivided by\b|\bover\b/gi, "/")
            .replace(/\bmultiplied by\b|\btimes\b/gi, "*")
            .replace(/\bplus\b/gi, "+")
            .replace(/\bminus\b/gi, "-")
            .replace(/\s*percent\b/gi, "%")
            .replace(/%\s+of\b/g, "% *")
            .replace(/\s+in\s+(?=[a-z°$€£][a-z°$€£ ]*$)/i, " to ")
            .replace(/\s+/g, " ")
            .trim();
    }

    // ---- emoji, home controls -----------------------------------------------
    // AGENT_KIT_BIN: helpers from elsewhere (tests/launcher-smoke runs the repo's bin/)
    readonly property string bin: Quickshell.env("AGENT_KIT_BIN") || home + "/.local/bin"
    property var emojis: []         // [[emoji, name, keywords], ...] from launcher-emoji
    property var lightNames: []     // [[name, "#hex" | "profile" | "on" | "off"], ...] from `lights list`
    property bool haveTv: false
    property bool haveNas: false
    readonly property string tvPy: home + "/.local/share/lgtv/venv/bin/python"
    readonly property string tvScript: home + "/.local/share/lgtv/tvctl.py"
    readonly property string nasPath: "/mnt/nas"

    onModeChanged: if (mode === "sessions") sessionsProc.running = true
    // Loaded once, on first use (~100 KB of JSON).
    Process {
        id: emojiProc
        command: [root.bin + "/launcher-emoji"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.emojis = JSON.parse(this.text); } catch (e) {}
                if (root.shown && root.mode === "emoji") root.refresh();
            }
        }
    }
    Process {
        running: true
        command: [root.bin + "/lights", "list"]
        stdout: StdioCollector {
            onStreamFinished: root.lightNames = this.text.split("\n").filter(l => l).map(l => l.split("\t"))
        }
    }
    Process {
        running: true
        command: ["sh", "-c", 'test -x "$1" && test -f "$2" && echo tv; test -d "$3" && echo nas',
                  "sh", root.tvPy, root.tvScript, root.nasPath]
        stdout: StdioCollector {
            onStreamFinished: { root.haveTv = /\btv\b/.test(this.text); root.haveNas = /\bnas\b/.test(this.text); }
        }
    }

    // ---- windows, games, Claude sessions -----------------------------------
    // Windows come from KWin's own KRunner plugin over D-Bus: the query
    // "window" lists them all, Run(id, "") raises one. Read on every open.
    property var wins: []           // [{ id, title, icon, desk }]
    property bool winsRead: false
    Process {
        id: winProc
        command: ["busctl", "--user", "--json=short", "call", "org.kde.KWin", "/WindowsRunner",
                  "org.kde.krunner1", "Match", "s", "window"]
        stdout: StdioCollector {
            onStreamFinished: {
                let w = [];
                try {
                    w = JSON.parse(this.text).data[0]
                        .filter(m => m[1] && m[0].startsWith("0_"))
                        .map(m => ({ id: m[0], title: m[1], icon: m[2],
                                     desk: ((m[5].subtext || {}).data || "").replace(/^Activate running window on /, "") }));
                } catch (e) {}
                root.wins = w;
                root.winsRead = true;
                if (root.shown && root.query) root.refresh();
            }
        }
    }
    property var games: []          // [{ id, title, sub, icon, iconFile, cmd }] from launcher-games; ranked with the apps
    Process {
        id: gamesProc
        command: [root.bin + "/launcher-games"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.games = JSON.parse(this.text); } catch (e) {}
                if (root.shown && root.query) root.refresh();
            }
        }
    }
    property var sessions: []       // [{ id, title, cwd, t }] from launcher-sessions, newest first
    property bool sessionsRead: false
    Process {
        id: sessionsProc
        command: [root.bin + "/launcher-sessions"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.sessions = JSON.parse(this.text); } catch (e) { root.sessions = []; }
                root.sessionsRead = true;
                if (root.shown && root.mode === "sessions") root.refresh();
            }
        }
    }

    function ago(ms) {
        const m = Math.round((Date.now() - ms) / 60000);
        return m < 1 ? "just now" : m < 60 ? m + " min ago" : m < 1440 ? Math.round(m / 60) + " h ago"
             : m < 2880 ? "yesterday" : Math.round(m / 1440) + " days ago";
    }
    function tilde(p) { return p.startsWith(home) ? "~" + p.slice(home.length) : p; }

    function windowItem(w, s) {
        return { title: w.title, sub: "Window · " + (w.icon || "app") + (w.desk ? " · " + w.desk : ""),
                 icon: w.icon || "", glyph: "\u{F05AF}", match: s, rank: s, window: w.id };
    }
    // A recent file or folder: Enter opens it (folders in Dolphin), Shift+Enter
    // shows a file in its folder.
    function fileItem(f, s) {
        const name = f.path.split("/").pop() || f.path;
        const parent = tilde(f.path.slice(0, f.path.length - name.length - 1) || "/");
        const days = (Date.now() / 1000 - f.t) / 86400;
        const ext = (name.match(/\.([^.]+)$/) || ["", ""])[1].toLowerCase();
        const icon = f.dir ? "folder"
            : /^(png|jpe?g|gif|webp|svg|bmp|tiff?|heic|avif)$/.test(ext) ? "image-x-generic"
            : /^(mp4|mkv|webm|mov|avi)$/.test(ext) ? "video-x-generic"
            : /^(mp3|flac|ogg|opus|wav|m4a)$/.test(ext) ? "audio-x-generic"
            : ext === "pdf" ? "application-pdf"
            : /^(zip|tar|gz|xz|zst|7z|rar)$/.test(ext) ? "package-x-generic"
            : "text-x-generic";
        return { title: name, sub: (f.dir ? "Folder · " : "File · ") + parent, icon: icon,
                 glyph: f.dir ? "\u{F024B}" : "\u{F0214}", file: f.path, dir: f.dir,
                 match: s, rank: 0.85 * s + 4 * Math.log(1 + f.score) + (days < 1 ? 6 : days < 7 ? 3 : 0) };
    }

    // Which characters of `t` the query matched, by the same rules as score():
    // a prefix, a word start, initials, a substring, or letters within a word.
    function matchIdx(q, t) {
        if (!q || !t) return null;
        const tl = t.toLowerCase(), range = (a, b) => Array.from({ length: b - a }, (_, k) => a + k);
        if (tl.startsWith(q)) return range(0, q.length);
        const words = [], re = /[^\s\-_.]+/g;
        let m;
        while ((m = re.exec(tl))) words.push([m.index, m[0]]);
        for (const [p, w] of words)
            if (w.startsWith(q)) return range(p, p + q.length);
        if (q.length > 1 && words.map(w => w[1][0]).join("").startsWith(q))
            return words.slice(0, q.length).map(w => w[0]);
        const i = tl.indexOf(q);
        if (i >= 0) return range(i, i + q.length);
        for (const [p, w] of words) {
            const idx = [];
            for (let j = 0; j < w.length && idx.length < q.length; j++)
                if (w[j] === q[idx.length]) idx.push(p + j);
            if (idx.length === q.length) return idx;
        }
        return null;
    }
    // `t` as styled text with the matched characters bold, in the mode's color
    function markup(t, q) {
        const esc = s => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
        const idx = matchIdx(q, t);
        if (!idx || !idx.length) return esc(t);
        const on = new Set(idx), col = Qt.lighter(cTint, 1.3).toString();
        let s = "", run = "";
        for (let k = 0; k <= t.length; k++) {
            if (k < t.length && on.has(k)) { run += t[k]; continue; }
            if (run) { s += "<font color=\"" + col + "\"><b>" + esc(run) + "</b></font>"; run = ""; }
            if (k < t.length) s += esc(t[k]);
        }
        return s;
    }
    // What Enter does on a row, for its chip ("" = nothing, no chip)
    function enterLabel(it) {
        if (!it) return "";
        if (it.claudeAsk) return !arg ? "" : answer && answerFor === arg && !answering ? "Copy" : answering ? "" : "Ask";
        if (it.setQuery) return "Go";
        if (it.toggleSounds) return !sounds ? "" : soundOn ? "Mute" : "Unmute";
        if (it.copy) return "Copy";
        if (it.calc) return calcOut ? "Copy" : "";
        if (it.weather) return weather && weather.url ? "Forecast" : "";
        if (it.dir && mode === "files") return "Into";
        if (it.entry || it.file || it.action) return "Open";
        if (it.window) return "Switch";
        if (it.cmd) return mode === "sessions" ? "Resume" : mode === "run" ? "Run" : it.histKey ? "Play" : "Run";
        return "";
    }

    function gameItem(g, s) {
        const h = history[g.id];
        return { title: g.title, sub: "Game · " + g.sub, icon: g.iconFile || g.icon, glyph: "\u{F02B4}",
                 match: s, rank: s + (h ? Math.min(10, h.n) : 0), cmd: g.cmd, histKey: g.id };
    }
    function windowResults() {
        const q = arg.toLowerCase();
        const out = [];
        for (const w of wins) {
            const s = q ? Math.max(score(q, w.title), 0.9 * score(q, w.icon)) : 1;
            if (s > 0) out.push(windowItem(w, s));
        }
        if (q) out.sort((a, b) => b.rank - a.rank);
        if (!out.length) out.push({ title: !winsRead ? "Looking for windows…" : wins.length ? "No window like that" : "No open windows",
                                    sub: "Windows", glyph: "\u{F05AF}" });
        return out;
    }
    // Run: what you type (top), then commands run from here before, newest
    // first, filtered by what you've typed. With the box empty Enter re-runs
    // the newest; Shift+Enter on a past command puts it in the box to edit.
    function runItem(c, sub) {
        return { title: c, sub: sub, glyph: "\u{F018D}", accent: true,
                 cmd: ["kitty", "--hold", "sh", "-c", c], histKey: "run:" + c, runCmd: c };
    }
    function runResults() {
        const q = arg.toLowerCase();
        const past = Object.keys(history).filter(k => k.startsWith("run:"))
                           .map(k => ({ c: k.slice(4), n: history[k].n, t: history[k].t }))
                           .filter(p => p.c !== arg && (!q || p.c.toLowerCase().includes(q) || score(q, p.c) >= 30))
                           .sort((a, b) => b.t - a.t)
                           .slice(0, arg ? maxRows - 1 : maxRows)
                           .map(p => Object.assign(runItem(p.c, ago(p.t) + (p.n > 1 ? " · " + p.n + " runs" : "")),
                                                   { accent: false, past: true }));
        if (arg) return [Object.assign(runItem(arg, "Run in kitty"), { literal: true })].concat(past);
        return past.length ? past : [{ title: "Run a command…", sub: "Run in kitty", glyph: "\u{F018D}", accent: true }];
    }

    function sessionResults() {
        const q = arg.toLowerCase();
        const out = [];
        for (const c of sessions) {
            const s = q ? Math.max(score(q, c.title), 0.7 * score(q, tilde(c.cwd).split("/").pop())) : 1;
            if (s <= 0) continue;
            out.push({ title: c.title, sub: tilde(c.cwd) + " · " + ago(c.t), glyph: "\u{F06A9}", accent: true,
                       match: s, rank: s - (Date.now() - c.t) / 86400000 / 30,
                       sessionId: c.id,
                       cmd: ["env", "AGENT_WORKDIR=" + c.cwd, bin + "/agent-launch", "--resume", c.id] });
        }
        if (q) {
            if (out.some(r => r.match >= 55)) for (let i = out.length - 1; i >= 0; i--) if (out[i].match < 40) out.splice(i, 1);
            out.sort((a, b) => b.rank - a.rank);
        }
        if (!out.length) out.push({ title: !sessionsRead ? "Reading your sessions…" : sessions.length ? "No session like that" : "No Claude Code sessions yet",
                                    sub: "Claude Code", glyph: "\u{F06A9}" });
        return out;
    }

    function homeItems(q) {
        const out = [];
        if (haveTv) {
            const tv = a => [tvPy, "-I", tvScript, a];
            out.push({ title: "TV Off", sub: "Home · turn the TV off", glyph: "\u{F083B}",
                       words: "tv television screen off", cmd: tv("off") });
            out.push({ title: "TV On", sub: "Home · wake the TV", glyph: "\u{F0502}",
                       words: "tv television screen on", cmd: tv("on") });
        }
        if (haveNas)
            out.push({ title: "NAS", sub: "Home · open " + nasPath, glyph: "\u{F08F3}",
                       words: "nas network storage files share", cmd: ["kde-open", nasPath] });
        // Colors and profiles only once you're clearly asking for lights, so
        // typing "red" or "white" doesn't fill the list with lighting rows.
        const asking = /^(lig|rgb)/.test(q);
        const lights = (name, sub, glyph, swatch, bonus) => ({
            title: "Lights: " + name.charAt(0).toUpperCase() + name.slice(1), sub: "Home · " + sub,
            glyph: glyph, swatch: swatch, words: "lights rgb", bonus: bonus || 0,
            phrases: ["lights " + name, "light " + name, "rgb " + name],
            cmd: [bin + "/lights", name], noRipple: true });
        for (const [name, kind] of lightNames) {
            if (kind === "on") out.push(lights("on", "your usual lighting", "\u{F06E9}", "", 2));
            else if (kind === "off") out.push(lights("off", "all dark", "\u{F0E50}", "", 1));
            else if (asking && kind === "profile") out.push(lights(name, "OpenRGB profile", "\u{F0E0C}", ""));
            else if (asking) out.push(lights(name, kind, "●", kind));
        }
        const hex = /^(?:lights?|rgb)\s+(#?[0-9a-f]{6})$/i.exec(q);
        if (hex && lightNames.length) {
            const h = "#" + hex[1].replace("#", "").toLowerCase();
            out.push(Object.assign(lights(h, "custom color", "●", h), { phrases: [q], bonus: 30 }));
        }
        return out;
    }

    function emojiResults() {
        if (!emojis.length) {
            if (!emojiProc.running) emojiProc.running = true;
            return [{ title: "Finding the emoji…", sub: "Emoji", glyph: "\u{F01F5}" }];
        }
        const q = arg.toLowerCase();
        const out = [];
        for (let i = 0; i < emojis.length; i++) {
            const [e, name, kw] = emojis[i];
            const h = history["emoji:" + e];
            const used = h ? 20 + Math.min(10, h.n) : 0;
            let s;
            if (!q) s = used ? used : (i < 40 ? 1 - i / 100 : 0);  // recent first, then the classics
            else s = Math.max(score(q, name), 0.7 * Math.max(0, ...kw.split(" ").map(k => score(q, k))));
            if (s <= 0) continue;
            out.push({ title: name, sub: kw.split(" ").slice(0, 6).join(", "), emoji: e, match: s, rank: s + (q ? used / 2 : 0) + (1 - i / emojis.length),
                       copy: e });
        }
        if (q && out.some(r => r.match >= 55)) for (let i = out.length - 1; i >= 0; i--) if (out[i].match < 40) out.splice(i, 1);
        out.sort((a, b) => b.rank - a.rank);
        if (!out.length) return [{ title: "No emoji for that", sub: "Emoji", glyph: "\u{F01F2}" }];
        return out.slice(0, maxRows);
    }

    // ---- search -------------------------------------------------------------
    readonly property var systemItems: [
        { title: "Lock Screen", sub: "System", glyph: "\u{F033E}", words: "lock screen",
          cmd: ["loginctl", "lock-session"] },
        { title: "Sleep", sub: "System", glyph: "\u{F0904}", words: "sleep suspend",
          cmd: ["systemctl", "suspend"] },
        { title: "Restart", sub: "System", glyph: "\u{F0709}", words: "restart reboot",
          cmd: ["qdbus6", "org.kde.LogoutPrompt", "/LogoutPrompt", "promptReboot"] },
        { title: "Shut Down", sub: "System", glyph: "\u{F0425}", words: "shut down shutdown power off poweroff",
          cmd: ["qdbus6", "org.kde.LogoutPrompt", "/LogoutPrompt", "promptShutDown"] },
        { title: "Log Out", sub: "System", glyph: "\u{F0343}", words: "log out logout sign out",
          cmd: ["qdbus6", "org.kde.LogoutPrompt", "/LogoutPrompt", "promptLogout"] },
        // these switch the launcher into a mode instead of running anything
        { title: "Emoji", sub: "Launcher · or type  : ", glyph: "\u{F01F5}",
          words: "emoji emoticon smiley", setQuery: ":" },
        { title: "Windows", sub: "Launcher · or type  w ", glyph: "\u{F05AF}",
          words: "windows switch window task switcher", setQuery: "w " },
        { title: "Claude Code Sessions", sub: "Launcher · or type  c ", glyph: "\u{F06A9}",
          words: "claude sessions resume continue history", setQuery: "c " }
    ]

    // the sounds toggle as a search row; Enter flips it and the launcher stays open
    function soundsItem() {
        return { title: "Launcher sounds: " + (!sounds ? "disabled" : !soundOn ? "off" : dnd ? "on (quiet: Do Not Disturb)" : "on"),
                 sub: "Launcher · Enter to " + (soundOn ? "mute" : "unmute") + " · or Ctrl+M",
                 glyph: soundOn && sounds ? "\u{F057E}" : "\u{F0581}",
                 words: "sounds sound mute unmute audio quiet whoosh chime noise", toggleSounds: true };
    }

    // 0 = no match; higher is better
    function score(q, text) {
        if (!text) return 0;
        const t = text.toLowerCase();
        if (t === q) return 100;
        // tighter matches win ties: "fire" fits Firefox better than Firewall Configuration
        const tight = 8 * q.length / t.length;
        if (t.startsWith(q)) return 80 + tight;
        const words = t.replace(/'/g, "").split(/[\s\-_.]+/).filter(w => w);
        if (words.some(w => w.startsWith(q))) return 60 + tight;
        // initials: "bg" -> Baldur's Gate, "lc" -> LibreOffice Calc
        if (q.length > 1 && words.map(w => w[0]).join("").startsWith(q)) return 55;
        if (t.includes(q)) return 40;
        // subsequence within one word ("ffx" -> firefox), weaker the more it
        // is spread out. Across words it matched nearly anything ("fire" ->
        // LibreOffice Writer), so that's left to the initials rule above.
        let best = 0;
        for (const w of words) {
            let i = 0, first = -1, last = -1;
            for (let j = 0; j < w.length && i < q.length; j++)
                if (w[j] === q[i]) { if (first < 0) first = j; last = j; i++; }
            if (i === q.length) best = Math.max(best, 30 - (last - first + 1 - q.length));
        }
        return best > 0 ? Math.max(5, best) : 0;
    }

    // Usage bonus from recent launches (daily firefox ~130 -> +29, a few
    // times a week ~5 -> +11). Launches from here are in it too (recordLaunch),
    // so the launcher's own history no longer adds to apps (games still use it).
    function frecency(id) {
        return 6 * Math.log(1 + (kdeUsage[id] || 0));
    }
    // Tell KDE an app was launched, as Kickoff does, so it counts toward
    // "most used" here and in Kickoff's frequently used.
    function recordLaunch(id) {
        Quickshell.execDetached(["busctl", "--user", "call", "org.kde.ActivityManager", "/ActivityManager/Resources",
                                 "org.kde.ActivityManager.Resources", "RegisterResourceEvent", "susu",
                                 "org.kde.plasma.kicker", "0", "applications:" + id + ".desktop", "0"]);
    }

    readonly property string mode: query.startsWith("?") ? "claude"
                                   : query.startsWith("=") ? "calc"
                                   : query.startsWith(">") ? "run"
                                   : query.startsWith(":") ? "emoji"
                                   : query.startsWith("w ") ? "windows"
                                   : query.startsWith("c ") ? "sessions"
                                   : query.startsWith("~/") || query.startsWith("/") ? "files" : "apps"
    readonly property string arg: mode === "apps" ? query.trim() : mode === "files" ? query : query.slice(1).trim()
    // what matched letters are highlighted against: in Files, what follows the last slash
    readonly property string hlQuery: (mode === "files" ? splitPath(query)[1] : arg).toLowerCase()

    function isArithmetic(s) {
        return /^[\d\s.,+\-*\/^%()]+$/.test(s) && /\d/.test(s) && /[+\-*\/^%]/.test(s.replace(/^-/, ""));
    }

    // Deferred: this handler can run before the `mode`/`arg` bindings have
    // seen the new query, which ranked the previous query (and a voice
    // transcript, set in one go, was never ranked at all).
    onQueryChanged: { sel = 0; selFresh = true; expandedApp = ""; drawerSel = -1; Qt.callLater(refresh); }
    // set when the query changes (or the launcher opens) until the next
    // refresh, which picks the starting row: 0, or none (-1) in an empty Run
    // box, so Enter can't re-run the last command by accident
    property bool selFresh: false

    // The app list is scanned in the background on first use: touch it at
    // startup, and re-rank whenever it fills in or an app is (un)installed.
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { if (root.shown) root.refresh(); }
    }
    Component.onCompleted: {
        DesktopEntries.applications.values.length;
        indexProc.running = true;
        rehomeLater.restart();      // and settle the surface onto a real screen once started
    }

    // ---- app actions ----------------------------------------------------------
    // Shift+Enter on an app with actions lists them under it (again hides them).
    property string expandedApp: ""
    function actionItem(e, a) {
        return { title: a.name, sub: e.name + " · action", icon: a.icon || e.icon, action: a, actApp: e };
    }
    function withActions(list) {
        if (!expandedApp) return list;
        const i = list.findIndex(r => r.entry && r.entry.id === expandedApp);
        if (i < 0) return list;
        const e = list[i].entry;
        const kids = e.actions.map(a => Object.assign(actionItem(e, a), { child: true, sub: "" }));
        return list.slice(0, i + 1).concat(kids, list.slice(i + 1));
    }
    function toggleActions(i) {
        const e = results[i].entry;
        const open = expandedApp !== e.id;
        expandedApp = open ? e.id : "";
        refresh();
        const j = results.findIndex(r => r.entry && r.entry.id === e.id);
        selectRow(open ? j + 1 : j);
    }
    // select a row and scroll it into view (a refresh scrolls back to the top)
    function selectRow(i) {
        sel = i;
        list.positionViewAtIndex(i, ListView.Contain);
    }

    function wantsCalc() { return mode === "calc" || (mode === "apps" && isArithmetic(arg)); }

    function refresh() {
        if (answerFor && (mode !== "claude" || arg !== answerFor)) clearAnswer();
        calcOut = "";
        if (wantsCalc()) runQalc();
        if (mode === "claude") {
            results = [{ title: arg ? arg : "Ask Claude…", sub: "Answers right here · Shift+Enter opens Claude Code",
                         glyph: "\u{F06A9}", accent: true, claudeAsk: true }];
            return;
        }
        if (mode === "run") {
            results = runResults();
            if (selFresh && !arg && results.length && results[0].past) sel = -1;
            selFresh = false;
            return;
        }
        selFresh = false;
        if (mode === "calc") { results = [calcItem()]; return; }
        if (mode === "emoji") { results = emojiResults(); return; }
        if (mode === "windows") { results = windowResults(); return; }
        if (mode === "sessions") { results = sessionResults(); return; }
        if (mode === "files") { results = pathResults(); return; }

        const q = arg.toLowerCase();
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        // Empty search box: the pinnedTop most-used apps, then every other
        // app A–Z (a divider above the first), in a list that scrolls.
        if (!q) {
            const item = e => ({ title: e.name, sub: e.genericName || e.comment || "", icon: e.icon,
                                 entry: e, match: 0, rank: frecency(e.id) });
            const top = apps.map(item).filter(r => r.rank > 0.5)
                            .sort((a, b) => b.rank - a.rank || a.title.localeCompare(b.title))
                            .slice(0, pinnedTop);
            const pinned = new Set(top.map(r => r.entry.id));
            const az = apps.filter(e => !pinned.has(e.id)).map(item)
                           .sort((a, b) => a.title.localeCompare(b.title, undefined, { sensitivity: "base" }));
            top.forEach((r, i) => { r.pinned = true; r.sub = ""; if (!i) r.caption = "Most used"; });
            if (top.length && az.length) { az[0].divider = true; az[0].caption = "All apps"; }
            results = withActions(top.concat(az));
            return;
        }
        let out = [];
        for (const e of apps) {
            const s = Math.max(score(q, e.name), 0.8 * score(q, e.genericName),
                              0.6 * Math.max(0, ...(e.keywords || []).map(k => score(q, k))),
                              0.5 * score(q, e.id));
            if (s <= 0) continue;
            out.push({ title: e.name, sub: e.genericName || e.comment || "", icon: e.icon,
                       entry: e, match: s, rank: s + frecency(e.id) });
        }
        // App actions (Firefox "New Private Window", Steam "Library"...): by
        // name on a clear match, or "app action" ("firefox private").
        if (q.length >= 3) {
            const qw = q.split(/\s+/);
            for (const e of apps) {
                if (!e.actions.length) continue;
                const appS = qw.length > 1 ? score(qw[0], e.name) : 0;
                const rest = qw.slice(1).join(" ");
                for (const a of e.actions) {
                    let s = 0;
                    if (appS >= 55 && rest) { const r = score(rest, a.name); if (r >= 40) s = (appS + r) / 2 + 5; }
                    else if (qw.length === 1) { const r = score(q, a.name); if (r >= 60) s = 0.75 * r; }
                    if (s > 0) out.push(Object.assign(actionItem(e, a), { match: s, rank: s + 0.5 * frecency(e.id) }));
                }
            }
        }
        // Games rank like apps (a Steam shortcut with the same name wins).
        // Open windows only on a clear match, below the app itself and at
        // most two, so typing an app's name still opens a new one first.
        const appNames = new Set(out.map(r => r.title.toLowerCase()));
        for (const g of games) {
            const s = score(q, g.title);
            if (s > 0 && !appNames.has(g.title.toLowerCase())) out.push(gameItem(g, s));
        }
        // Recent files and folders on a clear match (word start or better),
        // at most three, ranked a little under apps.
        if (q.length >= 2) {
            const fileRows = [];
            for (const f of recentFiles) {
                if (f.path === nasPath) continue;     // "nas" has its own row
                const s = score(q, f.path.split("/").pop());
                if (s >= 55) fileRows.push(fileItem(f, s));
            }
            fileRows.sort((a, b) => b.rank - a.rank);
            out = out.concat(fileRows.slice(0, 3));
        }
        // Any file or folder under ~ by name (the index), from 3 letters, on a
        // word-start match (a substring from 4). These go below everything
        // else, at most three, so a file never pushes an app off the top.
        const indexRows = [];
        if (q.length >= 3) {
            const seen = new Set(out.filter(r => r.file).map(r => r.file));
            for (const f of fileIndex) {
                if (seen.has(f.path) || !subseq(q, f.nl)) continue;
                const s = score(q, f.name);
                if (s < 55 && !(s >= 40 && q.length >= 4)) continue;
                const it = fileItem({ path: f.path, dir: f.dir, score: 0, t: 0 }, s);
                it.rank = s - 2 * Math.max(0, f.depth - 2) + (f.dir ? 3 : 0);
                indexRows.push(it);
            }
            indexRows.sort((a, b) => b.rank - a.rank || a.title.localeCompare(b.title));
            indexRows.splice(3);
        }
        const winRows = [];
        for (const w of wins) {
            const s = Math.max(score(q, w.title), 0.9 * score(q, w.icon));
            if (s >= 55) winRows.push(windowItem(w, 0.9 * s));
        }
        winRows.sort((a, b) => b.rank - a.rank);
        out = out.concat(winRows.slice(0, 2));
        if (q) for (const it of systemItems.concat(homeItems(q), [soundsItem()])) {
            const s = Math.max(score(q, it.title), ...it.words.split(" ").map(w => 0.9 * score(q, w)),
                               ...(it.phrases || []).map(f => score(q, f)));
            if (s > 0) out.push(Object.assign({ match: s, rank: s + (it.bonus || 0) }, it));
        }
        // Once something matches a word start or better, drop the loose
        // (substring / scattered-letter) matches; frecency can't lift them back.
        if (q && out.some(r => r.match >= 55)) out = out.filter(r => r.match >= 40);
        out.sort((a, b) => b.rank - a.rank || a.title.localeCompare(b.title));
        // The window is sized for maxRows rows, calculator and weather rows included.
        const calc = isArithmetic(arg);
        const wx = wantsWeather(q);
        if (wx) out = out.filter(r => !r.window);     // "weather" shouldn't list a weather site's tab
        out = out.slice(0, (calc ? maxRows - 1 : maxRows) - (wx ? 1 : 0) - indexRows.length);
        if (indexRows.length) {
            if (out.length) { indexRows[0].divider = true; indexRows[0].caption = "Files"; }
            out = out.concat(indexRows);
        }
        if (calc) out.unshift(calcItem());
        if (wx) { out.unshift(weatherItem()); fetchWeather(); }
        results = withActions(out);
    }

    // ---- weather --------------------------------------------------------------
    // Typing "weather" or "forecast" (from "wea" / "fore") puts the weather on
    // top: now, today's high and low and the chance of rain, with the coming
    // days in the peek drawer; Enter opens the full forecast. bin/launcher-weather
    // fetches it from Open-Meteo for the place set with `launcher-weather --set`
    // and caches it for 10 minutes. `? will it rain tomorrow` gets the same
    // forecast handed to Claude (weatherWords), so it answers from real data.
    property var weather: null
    readonly property var weatherWords: /\b(weather|forecast|rain\w*|snow\w*|temperature|degrees|cold|warm|hot|freez\w*|umbrella|jacket|coat|wind\w*|sunny|cloudy|storm\w*|humid\w*|sunset|sunrise)\b/i
    function wantsWeather(q) {
        if (q.length < 3) return false;
        return ["weather", "forecast"].some(w => w.startsWith(q.split(/\s+/)[0]) && (q.length >= 3))
            || /^(weather|forecast)\b/.test(q);
    }
    function weatherItem() {
        const w = weather;
        const base = { glyph: "\u{F0590}", accent: true, weather: true, literal: true };
        if (!w) return Object.assign(base, { title: "Checking the weather…", sub: "Open-Meteo" });
        if (w.kind !== "weather")
            return Object.assign(base, { title: "No weather", sub: w.error || "launcher-weather failed" });
        const u = "°", n = w.now, t = w.today;
        return Object.assign(base, {
            title: n.temp + u + "  " + n.desc, glyph: n.glyph,
            sub: w.place + " · H " + t.hi + u + "  L " + t.lo + u + " · " + t.pop + "% rain · feels " + n.feels + u
                 + (w.stale ? " · offline" : "") });
    }
    function fetchWeather() {
        if (weatherProc.running) return;
        if (weather && weather.kind === "weather" && Date.now() / 1000 - weather.t < 600 && !weather.stale) return;
        weatherProc.command = [bin + "/launcher-weather"];
        weatherProc.running = true;
    }
    Process {
        id: weatherProc
        stdout: StdioCollector {
            onStreamFinished: {
                let d;
                try { d = JSON.parse(this.text); } catch (e) {}
                root.weather = d && typeof d === "object" ? d : { kind: "none", error: "launcher-weather failed" };
                const i = root.results.findIndex(r => r.weather);
                if (i >= 0) {
                    const r = root.results.slice();
                    r[i] = root.weatherItem();
                    root.results = r;
                }
            }
        }
    }

    function calcItem() {
        return { title: calcOut || (arg ? "…" : "Calculate…"), sub: arg ? "= " + arg : "qalc",
                 glyph: "\u{F00EC}", accent: true, calc: true };
    }

    // One qalc at a time. A run only answers the expression it was started
    // for (qalcFor); if the query moved on while it ran, it is run again for
    // the new one when it exits, so the last edit is never left uncalculated
    // and Enter never copies the answer to an older expression.
    property string qalcFor: ""
    function runQalc() {
        if (!arg || qalc.running) return;   // onExited picks up the newest arg
        qalcFor = arg;
        qalc.command = ["qalc", "-t", arg];
        qalc.running = true;
    }

    Process {
        id: qalc
        onExited: if (root.wantsCalc() && root.arg && root.qalcFor !== root.arg) root.runQalc()
        stdout: StdioCollector {
            onStreamFinished: {
                if (root.qalcFor !== root.arg || !root.wantsCalc()) return;
                root.calcOut = this.text.trim().split("\n").pop();
                if (root.results.length && root.results[0].calc) {
                    const r = root.results.slice();
                    r[0] = root.calcItem();
                    root.results = r;
                }
            }
        }
    }

    // ---- quick answers (? …) -------------------------------------------------
    // Enter in Ask Claude streams a short answer from `claude -p` into the
    // card: no settings, no session saved, and one tool, WebSearch, for
    // questions about things after the model's training (AGENT_LAUNCHER_WEB=0
    // turns it off). Most questions never search and stay fast.
    readonly property string askModel: Quickshell.env("AGENT_LAUNCHER_MODEL") || "haiku"
    readonly property bool askWeb: Quickshell.env("AGENT_LAUNCHER_WEB") !== "0"
    function askSystem() {
        const now = new Date();
        return "You answer quick questions typed into a desktop launcher on a Linux PC (CachyOS, KDE Plasma). " +
            "Today is " + Qt.formatDateTime(now, "dddd d MMMM yyyy, h:mm AP t") + ". " +
            "Lead with the answer. Be brief: one to four short sentences, or a short list, under 90 words. " +
            "Markdown is rendered: use **bold**, `code` and short lists where they help, never headings or tables. " +
            "No preamble, no follow-up offers. " +
            (askWeb ? "Use web search only when the answer depends on current or live information (news, weather, " +
                      "prices, scores, latest versions, recent events) or something you don't know; search at most once. " +
                      "When you searched, end with one source as a short markdown link, not a list. " +
                      "If location matters and the user didn't give one, say which place you assumed from the time zone. " : "") +
            "If it really needs a long answer, other tools or the user's files, " +
            "give the short version and add that Shift+Enter continues in Claude Code.";
    }
    property string answer: ""
    property string answerFor: ""      // the question the answer belongs to
    property bool answering: false
    property bool searching: false     // a web search is under way
    property string answerErr: ""
    readonly property bool answerShown: mode === "claude" && !!answerFor

    function ask() {
        if (!arg) { card.nope(); return; }
        if (askProc.running) askProc.running = false;
        answer = ""; answerErr = ""; answerFor = arg; answering = true; searching = false;
        // stdin from /dev/null: with an open, silent stdin `claude -p` waits
        // 3 s for piped input before it starts.
        // a weather question: hand Claude the real forecast, so it needn't search
        const wx = weatherWords.test(arg) ? bin + "/launcher-weather" : "";
        // $1 = launcher-weather or "", $2 = the question, then claude and its options
        askProc.command = ["sh", "-c",
                           'wx=$1 q=$2; shift 2; ' +
                           'if [ -n "$wx" ] && w=$("$wx" --brief 2>/dev/null); then ' +
                           'exec "$@" --append-system-prompt "For weather questions use this forecast instead of searching, for this place unless the user names another. $w" "$q" </dev/null; fi; ' +
                           'exec "$@" "$q" </dev/null',
                           "sh", wx, arg, "claude", "-p", "--model", askModel,
                           "--tools", askWeb ? "WebSearch" : "", "--allowedTools", askWeb ? "WebSearch" : "", "--no-session-persistence",
                           "--strict-mcp-config", "--setting-sources", "", "--output-format", "stream-json",
                           "--include-partial-messages", "--verbose", "--system-prompt", askSystem()];
        askProc.running = true;
        askTimeout.restart();
    }
    function stopAnswer() {
        askTimeout.stop();
        if (askProc.running) askProc.running = false;
        if (answering && !answer) answerErr = "Stopped";
        answering = false; searching = false;
    }
    function clearAnswer() {
        stopAnswer();
        answer = ""; answerErr = ""; answerFor = "";
    }
    Timer { id: askTimeout; interval: 60000; onTriggered: { root.stopAnswer(); if (!root.answer) root.answerErr = "Claude took too long"; } }

    Process {
        id: askProc
        workingDirectory: root.rt
        stdout: SplitParser {
            onRead: (line) => {
                let d;
                try { d = JSON.parse(line); } catch (e) { return; }
                if (d.type === "stream_event" && d.event && d.event.type === "content_block_delta"
                        && d.event.delta && d.event.delta.type === "text_delta") {
                    root.searching = false;
                    root.answer += d.event.delta.text;
                } else if (d.type === "stream_event" && d.event && d.event.type === "content_block_start"
                        && d.event.content_block && d.event.content_block.type === "tool_use") {
                    // searching: drop any "let me look that up" said before it
                    root.searching = true;
                    root.answer = "";
                }
                else if (d.type === "result" && d.is_error)
                    root.answerErr = String(d.result || "Claude couldn't answer").slice(0, 160);
            }
        }
        onExited: (code) => {
            askTimeout.stop();
            if (!root.answering) return;
            root.answering = false; root.searching = false;
            if (!root.answer && !root.answerErr) root.answerErr = code === 0 ? "No answer" : "Claude couldn't answer (is it logged in?)";
            if (root.answer) card.answered();
        }
    }

    // ---- power --------------------------------------------------------------
    // Lock / Sleep / Shut down / Restart buttons at the right of the apps footer.
    // Lock and Sleep go at once; the other two take a second click within 3 s (the
    // first arms it and the footer says so), so a stray click costs nothing.
    // Shut down / Restart go through ksmserver, which closes apps and saves
    // the session properly instead of systemd pulling the rug out.
    readonly property var powerActions: [
        { kind: "lock",     icon: "system-lock-screen-symbolic", label: "Lock" },
        { kind: "sleep",    icon: "system-suspend-symbolic",  label: "Sleep" },
        { kind: "shutdown", icon: "system-shutdown-symbolic", label: "Shut down" },
        { kind: "reboot",   icon: "system-reboot-symbolic",   label: "Restart" }
    ]
    property string powerArmed: ""
    Timer { id: powerDisarm; interval: 3000; onTriggered: root.powerArmed = "" }
    function power(kind) {
        if (closeLater.running) return;
        if ((kind === "shutdown" || kind === "reboot") && powerArmed !== kind) {
            powerArmed = kind;
            powerDisarm.restart();
            return;
        }
        powerArmed = "";
        powerDisarm.stop();
        hide();
        Quickshell.execDetached(kind === "lock" ? ["loginctl", "lock-session"]
            : kind === "sleep" ? ["systemctl", "suspend"]
            : ["qdbus6", "org.kde.Shutdown", "/Shutdown", kind === "reboot" ? "logoutAndReboot" : "logoutAndShutdown"]);
    }
    readonly property bool powerShown: mode === "apps" && !listening

    // ---- footer -------------------------------------------------------------
    // A shortcut as it's shown in a footer chip: [text, icon?] parts. Shift,
    // Enter, Tab, Backspace and arrows are Nerd Font keyboard icons (the
    // Unicode arrows came from a fallback font, hairline thin); letters and
    // "esc" stay text.
    function keyParts(k) {
        const icon = { "\u21E7": "\u{F0636}", "\u21B5": "\u{F0311}", "Tab": "\u{F0312}",
                       "\u232B": "\u{F006E}", "\u2193": "\u{F0045}" };
        const text = { "Esc": "esc", "Alt+Z": "alt Z" };
        return k.split(" ").map(p => icon[p] ? [icon[p], true] : [text[p] || p, false]);
    }
    readonly property string footerLeft: powerArmed ? (powerArmed === "reboot" ? "Click again to restart" : "Click again to shut down")
        : listening ? (voxState === "recording" ? "Listening" : "Transcribing")
        : mode === "claude" ? (answering ? (answer ? "Claude is answering…" : searching ? "Claude is searching the web…" : "Claude is thinking…") : answer ? "Claude " + askModel : "Claude " + askModel + " · quick answers")
        : mode === "calc" || (results[0] && results[0].calc) ? "qalc"
        : mode === "emoji" ? emojis.length + " emoji"
        : mode === "run" ? "kitty"
        : mode === "windows" ? wins.length + (wins.length === 1 ? " window" : " windows")
        : mode === "sessions" ? "Claude Code · " + sessions.length + " recent sessions"
        : mode === "files" ? (results[0] && results[0].file ? results.length + (results.length === 1 ? " item" : " items") : "Files")
        : !arg ? "agent-kit" + (kitVersion ? " " + kitVersion : "") : results.length + (results.length === 1 ? " result" : " results")
    // In a mode with an empty box, Backspace goes back to apps: say so.
    // The selected row's chip says what Enter does, so the footer drops its
    // "↵" hint while one is showing (the answer panel has no rows, so it keeps it).
    readonly property bool chipShown: !answerShown && !!enterLabel(results[sel])
    readonly property var footerHints: (prefix && !arg && !listening && !answering
                                        ? modeHints.concat([["⌫", "Back"]]) : modeHints)
                                       .filter(h => h[0] !== "↵" || !chipShown)
    readonly property var modeHints: {
        if (listening) return [["Alt+Z", "Stop"], ["Esc", "Cancel"]];
        if (mode === "claude") {
            if (answering) return [["Esc", "Stop"]];
            if (answer) return [["↵", "Copy"], ["⇧ ↵", "Continue in Claude Code"]];
            return [["↵", "Ask"], ["⇧ ↵", "Open in Claude Code"]];
        }
        if (mode === "emoji") return [["↵", "Copy"]];
        if (mode === "calc" || (results[sel] && results[sel].calc)) return [["↵", "Copy"]];
        if (mode === "run") return sel < 0 ? [["↓", "Pick a past command"]]
                                 : results[sel] && results[sel].past ? [["↵", "Run"], ["⇧ ↵", "Edit"]] : [["↵", "Run"]];
        if (mode === "windows") return [["↵", "Switch"]];
        if (mode === "sessions") return [["↵", "Resume"]];
        if (mode === "files") {
            const it = results[sel], up = !splitPath(query)[1] && realDir(splitPath(query)[0]) !== "/";
            const h = [];
            if (it && it.file && !it.dir) h.push(["Tab", "Fill in"]);
            h.push(["⇧ Tab", "Up"]);
            if (it && it.file) h.push(["⇧ ↵", it.dir ? "Open in Dolphin" : "Show in folder"]);
            return h;
        }
        if (inDrawer) return [["↵", "Open in " + results[sel].title], ["Esc", "Back"]];
        if (results[sel] && results[sel].entry) {
            const h = [["↵", "Open"]];
            if (peekVisible && peek.kind === "app") h.push(["Tab", "Recent files"]);
            if (results[sel].entry.actions.length)
                h.push(["⇧ ↵", expandedApp === results[sel].entry.id ? "Hide actions" : "Actions"]);
            return h;
        }
        if (results[sel] && results[sel].window) return [["↵", "Switch to it"], ["Esc", "Close"]];
        if (results[sel] && results[sel].file)
            return results[sel].dir ? [["↵", "Open"], ["Esc", "Close"]] : [["↵", "Open"], ["⇧ ↵", "Show in folder"]];
        if (!arg) return [["?", "Ask"], ["w", "Windows"], ["c", "Sessions"]];
        return [["↵", "Open"], ["Esc", "Close"]];
    }

    // ---- run ----------------------------------------------------------------
    // Anything that keeps running (a terminal, a resumed Claude session, a
    // game, Dolphin) starts through kstart, which gives it its own systemd
    // unit. Started straight from here it stayed in agent-launcher.service's
    // cgroup, so restarting the launcher killed it (a resumed Claude Code
    // session died with every launcher update).
    function spawn(cmd) {
        Quickshell.execDetached(["kstart", "--"].concat(cmd));
    }
    // copyOnly: Shift+Enter (Ask: continue in Claude Code; Run history: edit)
    function activate(i, copyOnly) {
        const it = results[i];
        if (!it || closeLater.running) { if (!it) card.nope(); return; }
        if (it.claudeAsk) {
            if (!arg) { card.nope(); return; }
            if (copyOnly) {            // Shift+Enter: continue in Claude Code
                stopAnswer();
                spawn([bin + "/agent-launch", arg]);
                launchOut(false, true);
            } else if (answer && answerFor === arg && !answering) {
                Quickshell.execDetached(["wl-copy", "--", answer]);
                launchOut(true, false);
            } else if (!answering) {
                ask();
            }
            return;
        }
        if (it.setQuery) {
            setQuery(it.setQuery);
            return;
        }
        if (it.toggleSounds) {
            if (!sounds) { card.nope(); return; }
            toggleSounds();
            refresh();
            return;
        }
        if (it.past && copyOnly) {    // Shift+Enter on a past command: edit it first
            setQuery("> " + it.runCmd);
            return;
        }
        if (it.copy) {                // an emoji: onto the clipboard, then "Copied"
            // and the primary selection too, so middle-click and Shift+Insert
            // (what terminals paste) give the same emoji as Ctrl+V
            Quickshell.execDetached(["wl-copy", "--", it.copy]);
            Quickshell.execDetached(["wl-copy", "--primary", "--", it.copy]);
            if (it.emoji) {
                const h = Object.assign({}, history), k = "emoji:" + it.emoji;
                h[k] = { n: ((h[k] || {}).n || 0) + 1, t: Date.now() };
                history = h;
                historyFile.setText(JSON.stringify(h));
            }
            launchOut(true, true, it.emoji);
            return;
        }
        // Files: a folder goes in (click or Enter); Shift+Enter opens it in Dolphin
        if (mode === "files" && it.dir && !copyOnly) { pathInto(); return; }
        if (it.entry && copyOnly) {
            if (it.entry.actions.length) toggleActions(i);
            else card.nope();
            return;
        }
        if (it.calc) {
            if (!calcOut) { card.nope(); return; }
            Quickshell.execDetached(["wl-copy", "--", calcOut]);
        } else if (it.weather) {
            if (!weather || !weather.url) { card.nope(); return; }
            Qt.openUrlExternally(weather.url);
        } else if (it.action) {
            // through kstart, like apps, so it gets its own systemd scope
            spawn(it.action.command);
            recordLaunch(it.actApp.id);
        } else if (it.entry) {
            // kstart hands the app to KIO, which puts it in its own systemd scope,
            // so restarting this service never takes your apps down with it.
            Quickshell.execDetached(["kstart", "--application", it.entry.id]);
            recordLaunch(it.entry.id);
        } else if (it.file) {
            spawn(copyOnly && !it.dir ? ["dolphin", "--select", it.file] : ["kde-open", it.file]);
        } else if (it.window) {
            Quickshell.execDetached(["busctl", "--user", "call", "org.kde.KWin", "/WindowsRunner",
                                     "org.kde.krunner1", "Run", "ss", it.window, ""]);
        } else if (it.cmd) {
            spawn(it.cmd);
            if (it.histKey) {
                const h = Object.assign({}, history);
                h[it.histKey] = { n: ((h[it.histKey] || {}).n || 0) + 1, t: Date.now() };
                // run history keeps the 50 newest commands
                const runs = Object.keys(h).filter(k => k.startsWith("run:")).sort((a, b) => h[b].t - h[a].t);
                for (const k of runs.slice(50)) delete h[k];
                history = h;
                historyFile.setText(JSON.stringify(h));
            }
        } else {
            card.nope();
            return;
        }
        launchOut(it.calc, !it.noRipple);
    }

    // ---- UI -----------------------------------------------------------------
    PanelWindow {
        id: win
        // Always mapped, so opening is just a focus change (a frame) instead of
        // mapping a new surface (~35 ms, during which the first key you type
        // after Meta+Space would go to the old window). While hidden it sits on
        // the background layer, under every window, takes no input and draws
        // nothing, so fullscreen games keep direct scanout.
        // It covers the whole screen (transparent), so that while shown a
        // click anywhere outside the card closes it, without resizing the
        // surface on open.
        // visible/screen are set by rehome() (see "follow the display" above),
        // not bound: Quickshell doesn't recreate a layer surface when the
        // screen comes back, so rehome() does it by hand.
        visible: true
        screen: root.realScreen()
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.shown ? outside : null }
        // on screen at all: open, fading out, or the launch fling still flying
        readonly property bool drawn: root.shown || card.opacity > 0 || fling.running
        WlrLayershell.layer: drawn ? WlrLayer.Overlay : WlrLayer.Background
        WlrLayershell.namespace: "agent-launcher"
        // Frosted glass: the compositor blurs whatever is behind the card.
        // Regions are only rectangles, so the slanted card is blurred as a stack
        // of thin strips, each shifted along the lean (corners rounded too).
        // Strips 0–199 cover the card; 200–279 the peek drawer, as far as it's
        // pulled out (see peekPane). One list: a second Variants, joined or
        // nested as a sub-region, got no blur.
        // While hidden there's no blur region at all: the parked strips (below)
        // left a small frosted patch on the desktop, above the wallpaper on the
        // background layer, until a click on the desktop covered it.
        BackgroundEffect.blurRegion: drawn ? blurAll : null
        Region { id: blurAll; regions: blurStrips.instances }
        Variants {
            id: blurStrips
            model: Array.from({ length: 280 }, (_, i) => i)
            Region {
                required property var modelData
                readonly property bool drawer: modelData >= 200
                readonly property int n: drawer ? 80 : 200
                readonly property real h: drawer ? peekPane.ph : box.height
                readonly property int step: Math.max(drawer ? 4 : 3, Math.ceil(h / n))
                readonly property real sy: (drawer ? modelData - 200 : modelData) * step
                readonly property real mid: Math.min(sy + step / 2, h)
                readonly property real r: drawer ? peekPane.radius : box.radius
                readonly property real corner: mid < r ? r - Math.sqrt(r * r - (r - mid) * (r - mid))
                                             : mid > h - r ? r - Math.sqrt(r * r - (mid - h + r) * (mid - h + r)) : 0
                readonly property bool on: card.opacity > 0.6 && sy < h && (!drawer || peekPane.visible)
                // Unused strips fold onto a small patch inside the card instead of
                // going to zero size (after an empty one the rest of the list got
                // no blur). Not 1 px: KWin's blur failed on regions that small
                // ("Failed to create an offscreen framebuffer").
                readonly property real parkX: card.x + box.width / 2 - 20
                readonly property real parkY: card.y + 20
                // the drawer is square on its card side: only its outer corners round off
                x: !on ? parkX : drawer ? Math.round(card.x + peekPane.x + peekPane.ox - root.slant * mid)
                                        : Math.round(card.x + box.leanAt(mid) + corner)
                y: !on ? parkY : Math.round(card.y + (drawer ? peekPane.y : 0) + sy)
                width: !on ? 40 : drawer ? Math.max(8, Math.round(peekPane.reveal - corner)) : Math.round(box.width - 2 * corner)
                height: !on ? 16 : Math.max(drawer ? 4 : 3, Math.min(step, Math.ceil(h - sy)))
            }
        }
        WlrLayershell.keyboardFocus: root.shown ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        MouseArea {
            id: outside
            anchors.fill: parent
            acceptedButtons: Qt.AllButtons
            onPressed: root.hide()
        }

        Item {
            id: card
            width: 720
            height: box.height
            // nudged right so a typical tall card (the A–Z list) looks centred
            x: Math.round((win.width - width) / 2 + root.slantRest * 260 + glide * 26 + slide * slideSpan) + shake
            // slide: 0 in place .. 1 just past the screen's right edge (entry "slide")
            property real slide: 0
            readonly property real slideSpan: (win.width - width) / 2 + width + 60
            readonly property real y0: Math.round(win.height * 0.2)
            transformOrigin: Item.Top

            // "nope": a quick head-shake when Enter has nothing to run
            property real shake: 0
            function nope() {
                if (!root.motion) return;
                shakeAnim.restart();
                glyphTilt.restart();
            }
            SequentialAnimation {
                id: shakeAnim
                NumberAnimation { target: card; property: "shake"; to: -9; duration: 45; easing.type: Easing.OutQuad }
                NumberAnimation { target: card; property: "shake"; to: 8;  duration: 70; easing.type: Easing.InOutQuad }
                NumberAnimation { target: card; property: "shake"; to: -5; duration: 65; easing.type: Easing.InOutQuad }
                NumberAnimation { target: card; property: "shake"; to: 3;  duration: 60; easing.type: Easing.InOutQuad }
                NumberAnimation { target: card; property: "shake"; to: 0;  duration: 60; easing.type: Easing.OutQuad }
            }
            // an answer finished: the robot hops and double-blinks, pleased
            function answered() {
                if (!root.motion) return;
                hop.restart();
                doubleBlink.restart();
            }
            // Launching: an emoji pick throws a handful of that emoji; anything
            // else is flung (see `fling`, outside the card so its fade doesn't cut it).
            function celebrate(emoji) {
                if (!root.motion || !list.currentItem || !list.visible) return;
                if (emoji) {
                    const p = list.currentItem.mapToItem(card, 33, 28);
                    sparks.fire(p.x, p.y, root.cMode, emoji);
                } else {
                    fling.fire(list.currentItem);
                }
            }

            // Opens gliding down-left along its lean, leaning hard and straightening
            // as it lands (springy, OutBack); closes back up-right, quickly.
            // glide: 0 in place .. 1 up and to the right (see x)
            property real glide: 0
            state: root.shown ? "on" : root.slideIn ? "offSlide" : "off"
            states: [
                State { name: "on";  PropertyChanges { card.y: card.y0; card.opacity: 1; card.scale: 1; card.glide: 0
                                                       card.slide: 0; root.slant: root.slantRest } },
                // slide entry: off is just past the right edge, level and full size;
                // a launch still flies up and fades (the fling carries the eye)
                State { name: "offSlide"; PropertyChanges { card.y: card.y0 - (root.launched ? 48 : 0); card.opacity: 0
                                                       card.scale: root.launched ? 1.02 : 1
                                                       card.glide: 0; card.slide: root.launched ? 0 : 1
                                                       root.slant: root.launched ? 0.2 : 0.24 } },
                State { name: "off"; PropertyChanges { card.y: card.y0 - (root.launched ? 48 : 30); card.opacity: 0
                                                       card.scale: root.launched ? 1.02 : 0.96
                                                       card.glide: root.launched ? 1.4 : 1
                                                       root.slant: root.launched ? 0.2 : 0.26 } }
            ]
            transitions: [
                // slide entry: in from the right, leaning into the move and
                // straightening as it settles; out the same way, quicker
                Transition {
                    from: "offSlide"; to: "on"
                    enabled: root.motion
                    NumberAnimation { property: "opacity"; duration: root.mo.effectFast.d }
                    NumberAnimation { properties: "slide,y,scale,glide"; duration: root.mo.slideIn.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.slideIn.c }
                    NumberAnimation { target: root; property: "slant"; duration: root.mo.spatialSlow.d + 80; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialSlow.c }
                },
                Transition {
                    from: "on"; to: "offSlide"
                    enabled: root.motion
                    NumberAnimation { properties: "slide,scale,y"; duration: root.launched ? root.mo.exitDefault.d : root.mo.slideOut.d
                                       easing.type: Easing.BezierSpline; easing.bezierCurve: root.launched ? root.mo.exitDefault.c : root.mo.slideOut.c }
                    // opaque while it travels (offscreen by the end), then gone
                    SequentialAnimation {
                        PauseAnimation { duration: root.launched ? 0 : root.mo.slideOut.d - 40 }
                        NumberAnimation { target: card; property: "opacity"; duration: root.launched ? root.mo.exitDefault.d : 40 }
                    }
                    NumberAnimation { target: root; property: "slant"; duration: root.mo.slideOut.d
                                       easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.slideOut.c }
                },
                Transition {
                    to: "on"
                    enabled: root.motion
                    NumberAnimation { property: "opacity"; duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c }
                    NumberAnimation { properties: "scale,y,glide"; duration: root.mo.spatialDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialDefault.c }
                    NumberAnimation { target: root; property: "slant"; duration: root.mo.spatialSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialSlow.c }
                },
                Transition {
                    to: "off"
                    enabled: root.motion
                    NumberAnimation { properties: "opacity,scale,y,glide"; duration: root.launched ? root.mo.exitDefault.d : root.mo.exitFast.d
                                       easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.exitFast.c }
                    NumberAnimation { target: root; property: "slant"; duration: root.launched ? root.mo.exitDefault.d : root.mo.exitFast.d
                                       easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.exitFast.c }
                }
            ]

            // fresh: a soft drop shadow, the card lifted off the desktop. The
            // layer reaches `pad` past the card on every side: the lean puts the
            // lower-left corner outside the card's box, and a layer the size of
            // the box cut the shadow off there in a straight line, which the blur
            // then smeared into a faint rectangle.
            Shape {
                id: dropShadow
                readonly property real pad: Math.ceil(root.slantMax * 800)
                visible: root.fresh
                x: box.x - pad; y: box.y - pad
                width: box.width + 2 * pad; height: box.height + 2 * pad
                preferredRendererType: Shape.CurveRenderer
                transform: Translate { y: 20 }
                layer.enabled: visible
                layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 48; autoPaddingEnabled: true }
                ShapePath {
                    fillColor: Qt.rgba(0, 0, 0, 0.62)
                    strokeColor: "transparent"
                    PathSvg { path: root.paraInset(dropShadow.pad + root.slant * root.slantRef, dropShadow.pad,
                                                   box.width, box.height, root.slant, box.radius, 12) }
                }
            }
            // soft shadow + glow in the mode's color (fresh: wider and fainter)
            Repeater {
                model: root.fresh ? 7 : 4
                Shape {
                    required property int index
                    anchors.fill: box
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"
                        strokeWidth: root.fresh ? 4 : 3
                        strokeColor: root.fresh
                            ? root.tint(root.cTint, (ring.active ? 0.13 : 0.085) + root.micLevel * 0.22
                                                    - index * (ring.active ? 0.017 : 0.0115))
                            : root.tint(root.cTint, (ring.active ? 0.16 : 0.10) + root.micLevel * 0.22
                                                    - index * (ring.active ? 0.035 : 0.022))
                        PathSvg { path: box.outline(root.fresh ? -((index + 1) * 4 - 2) : -((index + 1) * 3 - 1.5)) }
                    }
                }
            }

            // Peek drawer: pulls out of the card's right side. Flush against the
            // card's (slanted) right edge, a little shorter than the card, square
            // where it meets the card and rounded at its outer corners. Opening,
            // its outer edge leads and the contents ride along, revealed by a mask
            // that ends at the card's edge, so it seems to slide out from under
            // the card; a soft shadow sits in the seam.
            Item {
                id: peekPane
                // Sized to what it shows (folder entries, text lines, the image's
                // shape), from 22 px below the card's top, at most down to 22 px
                // above its bottom. It never reaches past the card: on a short
                // card (one result) it may use all but 8 px top and bottom,
                // centred on the card.
                readonly property bool shortCard: box.height < 184
                readonly property real maxH: shortCard ? Math.max(60, box.height - 16) : box.height - 44
                readonly property real inset: shortCard ? (box.height - ph) / 2 : 22
                readonly property real needH: {
                    const dd = root.peek, foot = 52;
                    if (!dd) return 200;
                    if (dd.kind === "dir")      // a row per entry (+ "N more"), 22 px each
                        return dd.entries.length ? 58 + 22 * (dd.entries.length + (dd.count > dd.entries.length ? 1 : 0)) : 200;
                    if (dd.kind === "text") return 16 + Math.max(3, dd.lines.length) * 16 + foot;
                    if (dd.kind === "session") return 16 + 16 + sPrompt.implicitHeight + 14 + 16 + sReply.implicitHeight + foot;
                    if (dd.kind === "app") return 40 + dd.files.length * 36 + foot;
                    if (dd.kind === "weather") return 14 + dd.days.length * 34 + 8 + foot;
                    if (peekImg.visible) {
                        const r = peekImg.implicitWidth > 0 ? peekImg.implicitHeight / peekImg.implicitWidth : 0.65;
                        return 16 + Math.min(innerW * r, 520) + foot;
                    }
                    return 200;
                }
                property real ph: Math.round(Math.min(maxH, Math.max(120, needH)))
                Behavior on ph { enabled: root.motion && peekPane.t > 0.9; NumberAnimation { duration: root.mo.smoothDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.smoothDefault.c } }
                readonly property real pw: 400
                readonly property real radius: 16
                readonly property real k: root.slant
                // the card's right edge at the drawer's top, card coordinates
                readonly property real edge: root.slant * root.slantRef + box.width - root.slant * inset
                // the drawer's top-left corner in its own coordinates
                readonly property real ox: k * ph
                function lean(y) { return -k * y; }
                x: edge - ox
                y: inset
                width: ox + pw + 40       // room for the overshoot
                height: ph
                property real t: root.peekVisible ? 1 : 0
                Behavior on t {
                    enabled: root.motion
                    NumberAnimation { duration: root.peekVisible ? root.mo.spatialDefault.d : root.mo.exitFast.d
                                      easing.type: Easing.BezierSpline
                                      easing.bezierCurve: root.peekVisible ? root.mo.spatialDefault.c : root.mo.exitFast.c }
                }
                readonly property real reveal: pw * t
                visible: t > 0.005
                layer.enabled: visible
                layer.effect: MultiEffect {
                    maskEnabled: true
                    maskSource: drawerMask
                    maskThresholdMin: 0.5
                    maskSpreadAtMin: 1.0
                }
                Shape {
                    id: drawerMask
                    anchors.fill: parent
                    visible: false
                    layer.enabled: true
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "white"
                        strokeColor: "transparent"
                        PathSvg { path: root.paraPath(peekPane.ox, 0, Math.max(1, peekPane.reveal), peekPane.ph,
                                                      peekPane.k, peekPane.radius, 0) }
                    }
                }
                // a new file's preview fades in over the old one
                property real fade: 1
                Connections {
                    target: root
                    function onPeekChanged() { if (root.motion && peekPane.visible) peekFade.restart(); }
                }
                NumberAnimation { id: peekFade; target: peekPane; property: "fade"; from: 0.25; to: 1; duration: root.mo.effectDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectDefault.c }

                readonly property var d: root.peek
                readonly property real innerW: pw - 44
                readonly property real bodyH: ph - 58
                readonly property real cx: ox + 24        // content's left edge at y = 0
                // folder rows: 22 px slots from y = 14 to the details line; when not
                // everything fits, the last slot says "+ N more"
                readonly property int slots: Math.max(0, Math.floor(bodyH / 22))
                readonly property int dirRows: !d || d.kind !== "dir" ? 0
                    : d.count > Math.min(d.entries.length, slots) ? Math.max(0, Math.min(d.entries.length, slots - 1))
                    : d.entries.length

                // everything that moves with the drawer's face
                Item {
                    id: peekBody
                    width: parent.width
                    height: parent.height
                    x: -(1 - peekPane.t) * peekPane.pw

                    Shape {
                        anchors.fill: parent      // a sizeless Shape drew nothing inside the masked layer
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: root.cBase
                            strokeWidth: root.fresh ? 0 : 1
                            strokeColor: root.fresh ? "transparent" : root.tint(root.cTint, 0.14)
                            PathSvg { path: root.paraPath(peekPane.ox - 2, 0.5, peekPane.pw + 1.5, peekPane.ph - 1,
                                                          peekPane.k, peekPane.radius, 0) }
                        }
                    }
                    // fresh: the same glass as the card (wash, lit edge), a shade dimmer
                    // as it sits behind; the layer's mask clips it all to the drawer
                    Shape {
                        id: drawerGlass
                        visible: root.fresh
                        anchors.fill: parent
                        preferredRendererType: Shape.CurveRenderer
                        // the drawer's outline moved in by dd
                        function at(dd) {
                            return root.paraPath(peekPane.ox - 2 + dd, dd, peekPane.pw + 2 - 2 * dd, peekPane.ph - 2 * dd,
                                                 peekPane.k, peekPane.radius - dd, 0);
                        }
                        ShapePath {
                            strokeColor: "transparent"
                            fillGradient: LinearGradient {
                                x1: 0; y1: 0; x2: 0; y2: Math.min(peekPane.ph, 160)
                                GradientStop { position: 0; color: root.tint(root.cTint, 0.14) }
                                GradientStop { position: 1; color: "transparent" }
                            }
                            PathSvg { path: drawerGlass.at(1) }
                        }
                        ShapePath {
                            strokeColor: "transparent"
                            fillRule: ShapePath.OddEvenFill
                            fillGradient: LinearGradient {
                                x1: 0; y1: 0; x2: 0; y2: peekPane.ph
                                GradientStop { position: 0; color: Qt.tint(root.tint(root.cFg, 0.42), root.tint(root.cTint, 0.35)) }
                                GradientStop { position: Math.min(0.5, 90 / Math.max(1, peekPane.ph)); color: root.tint(root.cTint, 0.18) }
                                GradientStop { position: 1; color: root.tint(root.cTint, 0.08) }
                            }
                            PathSvg { path: drawerGlass.at(0) + " " + drawerGlass.at(1) }
                        }
                    }
                    // click: the same as Enter on the row
                    MouseArea {
                        x: 0; width: peekPane.ox + peekPane.pw; height: peekPane.ph
                        acceptedButtons: Qt.LeftButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: root.activate(root.sel, false)
                    }
                    // image / pdf page / video frame
                    Image {
                        id: peekImg
                        readonly property string src: !peekPane.d ? "" : peekPane.d.kind === "image" ? root.fileUrl(peekPane.d.path)
                                                      : peekPane.d.thumb ? root.fileUrl(peekPane.d.thumb) : ""
                        visible: !!src
                        source: src
                        asynchronous: true
                        cache: true
                        fillMode: Image.PreserveAspectFit
                        sourceSize.width: 800
                        sourceSize.height: 800
                        smooth: true; mipmap: true
                        width: peekPane.innerW; height: peekPane.bodyH
                        y: 16
                        x: peekPane.cx + peekPane.lean(y + height / 2)
                        opacity: peekPane.fade
                    }
                    // text: the first lines
                    Text {
                        visible: !!peekPane.d && peekPane.d.kind === "text"
                        text: visible ? peekPane.d.lines.join("\n") : ""
                        textFormat: Text.PlainText
                        font.family: "monospace"
                        font.pixelSize: 12
                        lineHeight: 1.15
                        color: root.tint(root.cFg, 0.78)
                        clip: true
                        width: peekPane.innerW; height: peekPane.bodyH
                        y: 16
                        x: peekPane.cx + peekPane.lean(y + height / 2)
                        opacity: peekPane.fade
                    }
                    // weather: the coming days, one row each
                    Repeater {
                        model: peekPane.d && peekPane.d.kind === "weather" ? peekPane.d.days : []
                        Item {
                            id: wday
                            required property var modelData
                            required property int index
                            width: peekPane.innerW
                            height: 34
                            y: 14 + index * 34
                            x: peekPane.cx + peekPane.lean(y + 17)
                            opacity: peekPane.fade
                            Text {
                                id: wdName
                                anchors.verticalCenter: parent.verticalCenter
                                width: 42
                                text: wday.modelData.name
                                color: root.cFg
                                font.family: root.uiFont; font.pixelSize: 14; font.weight: Font.DemiBold
                            }
                            Text {
                                id: wdIcon
                                anchors { left: wdName.right; verticalCenter: parent.verticalCenter }
                                width: 30
                                text: wday.modelData.glyph
                                color: root.cTint
                                font.family: root.glyphFont; font.pixelSize: 20
                            }
                            Text {
                                anchors { left: wdIcon.right; right: wdPop.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                text: wday.modelData.desc
                                color: root.cMuted
                                font.family: root.uiFont; font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                            Text {
                                id: wdPop
                                anchors { right: wdTemp.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                width: 40
                                horizontalAlignment: Text.AlignRight
                                text: wday.modelData.pop >= 20 ? wday.modelData.pop + "%" : ""
                                color: Qt.lighter(root.cTint, 1.2)
                                font.family: root.uiFont; font.pixelSize: 12
                            }
                            Text {
                                id: wdTemp
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                width: 74
                                horizontalAlignment: Text.AlignRight
                                textFormat: Text.StyledText
                                text: wday.modelData.hi + "°  <font color='" + root.cMuted + "'>" + wday.modelData.lo + "°</font>"
                                color: root.cFg
                                font.family: root.uiFont; font.pixelSize: 14
                            }
                        }
                    }
                    // folder: what's in it
                    Repeater {
                        model: peekPane.d && peekPane.d.kind === "dir" ? peekPane.d.entries : []
                        Row {
                            id: ent
                            required property var modelData
                            required property int index
                            spacing: 8
                            height: 22            // the glyph font's line is taller; rows are spaced by this
                            y: 14 + index * 22
                            x: peekPane.cx + peekPane.lean(y + 10)
                            visible: index < peekPane.dirRows
                            opacity: peekPane.fade
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                height: 22
                                verticalAlignment: Text.AlignVCenter
                                text: ent.modelData[0] === "d" ? "\u{F024B}" : "\u{F0214}"
                                color: ent.modelData[0] === "d" ? root.cTint : root.cMuted
                                font.family: root.glyphFont
                                font.pixelSize: 15
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: peekPane.innerW - 30
                                height: 19
                                verticalAlignment: Text.AlignVCenter
                                text: ent.modelData[1]
                                color: root.cFg
                                font.family: root.uiFont
                                font.pixelSize: 13
                                elide: Text.ElideRight
                            }
                        }
                    }
                    Text {
                        readonly property int more: !peekPane.d || peekPane.d.kind !== "dir" ? 0
                                                    : peekPane.d.count - peekPane.dirRows
                        visible: more > 0
                        height: 22
                        verticalAlignment: Text.AlignVCenter
                        text: "+ " + more + " more"
                        y: 14 + peekPane.dirRows * 22
                        x: peekPane.cx + peekPane.lean(y + 8)
                        color: root.cMuted
                        font.family: root.uiFont
                        font.pixelSize: 12
                    }
                    Text {    // empty folder / unreadable / anything else: the icon, big
                        readonly property bool bare: !!peekPane.d && (peekPane.d.kind === "other"
                                                      || (peekPane.d.kind === "dir" && !peekPane.d.entries.length)
                                                      || ((peekPane.d.kind === "pdf" || peekPane.d.kind === "video") && !peekPane.d.thumb))
                        visible: bare
                        text: peekPane.d && peekPane.d.kind === "dir" ? "\u{F0256}" : "\u{F0214}"
                        color: root.tint(root.cFg, 0.35)
                        font.family: root.glyphFont
                        font.pixelSize: Math.min(84, peekPane.bodyH * 0.7)
                        y: peekPane.bodyH / 2 - font.pixelSize / 2 + 8
                        x: peekPane.ox + peekPane.pw / 2 - font.pixelSize / 2 + peekPane.lean(y + font.pixelSize / 2)
                    }
                    // a Claude session: your last prompt, then the start of the reply
                    Text {
                        id: sYouLbl
                        visible: !!peekPane.d && peekPane.d.kind === "session"
                        y: 14
                        x: peekPane.cx + peekPane.lean(y + 7)
                        text: "YOU"
                        color: root.cMuted
                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                        opacity: peekPane.fade
                    }
                    Text {
                        id: sPrompt
                        visible: sYouLbl.visible
                        y: 31
                        x: peekPane.cx + peekPane.lean(y + height / 2)
                        width: peekPane.innerW
                        text: visible ? (peekPane.d.prompt || "\u2014") : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        maximumLineCount: 4
                        elide: Text.ElideRight
                        color: root.cFg
                        font.family: root.uiFont; font.pixelSize: 13
                        opacity: peekPane.fade
                    }
                    Text {
                        id: sClaudeLbl
                        visible: sYouLbl.visible
                        y: sPrompt.y + sPrompt.height + 14
                        x: peekPane.cx + peekPane.lean(y + 7)
                        text: "CLAUDE"
                        color: Qt.lighter(root.cTint, 1.2)
                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                        opacity: peekPane.fade
                    }
                    Text {
                        id: sReply
                        visible: sYouLbl.visible
                        y: sClaudeLbl.y + 17
                        x: peekPane.cx + peekPane.lean(y + height / 2)
                        width: peekPane.innerW
                        height: Math.max(16, peekPane.ph - 46 - y)
                        text: visible ? (peekPane.d.reply || "\u2014") : ""
                        textFormat: Text.PlainText
                        wrapMode: Text.Wrap
                        elide: Text.ElideRight
                        clip: true
                        lineHeight: 1.1
                        color: root.tint(root.cFg, 0.78)
                        font.family: root.uiFont; font.pixelSize: 12
                        opacity: peekPane.fade
                    }
                    // an app: its recent files (Tab moves into this list)
                    Text {
                        visible: !!peekPane.d && peekPane.d.kind === "app"
                        y: 14
                        x: peekPane.cx + peekPane.lean(y + 7)
                        width: peekPane.innerW
                        elide: Text.ElideRight
                        text: "RECENT IN " + (root.peekItem ? root.peekItem.title.toUpperCase() : "")
                        color: root.cMuted
                        font.family: root.uiFont; font.pixelSize: 10; font.weight: Font.DemiBold; font.letterSpacing: 1.2
                        opacity: peekPane.fade
                    }
                    Repeater {
                        model: peekPane.d && peekPane.d.kind === "app" ? peekPane.d.files : []
                        Item {
                            id: rf
                            required property var modelData
                            required property int index
                            readonly property bool on: root.drawerSel === index && root.inDrawer
                            y: 36 + index * 36
                            x: peekPane.cx - 10 + peekPane.lean(y + 17)
                            width: peekPane.innerW + 20
                            height: 34
                            visible: y + height < peekPane.ph - 42
                            opacity: peekPane.fade
                            Rectangle {
                                anchors.fill: parent
                                radius: 8
                                color: rf.on ? root.tint(root.cTint, 0.22) : rfArea.containsMouse ? root.tint(root.cFg, 0.06) : "transparent"
                                Behavior on color { enabled: root.motion; ColorAnimation { duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c } }
                            }
                            Text {
                                x: 10; anchors.verticalCenter: parent.verticalCenter
                                text: rf.modelData[1] ? "\u{F024B}" : "\u{F0214}"
                                color: rf.on ? root.cTint : root.cMuted
                                font.family: root.glyphFont; font.pixelSize: 17
                            }
                            Column {
                                x: 34; anchors.verticalCenter: parent.verticalCenter
                                width: parent.width - 44
                                Text {
                                    width: parent.width
                                    text: rf.modelData[0].split("/").pop()
                                    elide: Text.ElideMiddle
                                    color: root.cFg
                                    font.family: root.uiFont; font.pixelSize: 13
                                    font.weight: rf.on ? Font.DemiBold : Font.Normal
                                }
                                Text {
                                    width: parent.width
                                    text: root.tilde(rf.modelData[0].slice(0, rf.modelData[0].lastIndexOf("/")) || "/")
                                          + (rf.modelData[2] ? " · " + root.ago(rf.modelData[2] * 1000) : "")
                                    elide: Text.ElideLeft
                                    color: root.cMuted
                                    font.family: root.uiFont; font.pixelSize: 11
                                }
                            }
                            MouseArea {
                                id: rfArea
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.openRecent(rf.index)
                            }
                        }
                    }
                    // details along the bottom
                    Rectangle {
                        y: peekPane.ph - 38
                        x: peekPane.ox + 14 + peekPane.lean(y)
                        width: peekPane.pw - 28; height: 1
                        color: root.tint(root.cFg, 0.07)
                    }
                    Text {
                        y: peekPane.ph - 29
                        x: peekPane.cx + peekPane.lean(y + 10)
                        width: peekPane.innerW
                        text: root.peekInfo(peekPane.d)
                        color: root.cMuted
                        font.family: root.uiFont
                        font.pixelSize: 12
                        elide: Text.ElideRight
                    }
                }
                // the seam: a soft shadow cast by the card onto the drawer, fixed at
                // the card's edge while the drawer slides under it
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: peekPane.ox - peekPane.k * peekPane.ph / 2; y1: 0
                            x2: peekPane.ox - peekPane.k * peekPane.ph / 2 + 26; y2: 0
                            GradientStop { position: 0; color: Qt.rgba(0, 0, 0, 0.42) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathSvg { path: root.paraPath(peekPane.ox, 0, 30, peekPane.ph, peekPane.k, 0) }
                    }
                }
            }

            Rectangle {
                id: box
                width: parent.width
                height: col.height + 20
                radius: root.fresh ? 24 : 20
                color: "transparent"
                // horizontal shift that keeps something centred at card height y on the lean
                function leanAt(y) { return -root.slant * (y - root.slantRef); }
                // the card's outline, moved in by dd (negative: out)
                function outline(dd) {
                    return root.paraInset(root.slant * root.slantRef, 0, width, height, root.slant, radius, dd);
                }
                Shape {
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: root.cBase
                        strokeWidth: root.fresh ? 0 : 1
                        strokeColor: root.fresh ? "transparent" : root.tint(root.cTint, 0.12)
                        PathSvg { path: box.outline(0.5) }
                    }
                }
                // fresh: the glass picks up light and colour
                Shape {
                    visible: root.fresh
                    anchors.fill: parent
                    preferredRendererType: Shape.CurveRenderer
                    // a wash of the mode's colour down from the search row
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: Math.min(box.height, 190)
                            GradientStop { position: 0; color: root.tint(root.cTint, 0.20) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathSvg { path: box.outline(1) }
                    }
                    // a glow welling up from the top-left corner
                    ShapePath {
                        strokeColor: "transparent"
                        fillGradient: RadialGradient {
                            centerX: root.slant * root.slantRef + 30; centerY: 0
                            focalX: centerX; focalY: centerY
                            centerRadius: Math.max(260, box.width * 0.55)
                            GradientStop { position: 0; color: root.tint(root.cTint, 0.24) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathSvg { path: box.outline(1) }
                    }
                    // the edge: a 1 px ring lit from above, bright on top, nearly gone at the bottom
                    ShapePath {
                        strokeColor: "transparent"
                        fillRule: ShapePath.OddEvenFill
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: box.height
                            GradientStop { position: 0; color: Qt.tint(root.tint(root.cFg, 0.55), root.tint(root.cTint, 0.35)) }
                            GradientStop { position: Math.min(0.5, 110 / Math.max(1, box.height)); color: root.tint(root.cTint, 0.22) }
                            GradientStop { position: 1; color: root.tint(root.cTint, 0.10) }
                        }
                        PathSvg { path: box.outline(0) + " " + box.outline(1) }
                    }
                    // and a second, softer ring just inside it along the top
                    ShapePath {
                        strokeColor: "transparent"
                        fillRule: ShapePath.OddEvenFill
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: 44
                            GradientStop { position: 0; color: root.tint(root.cFg, 0.13) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                        PathSvg { path: box.outline(1) + " " + box.outline(2) }
                    }
                }
                // glass sheen: a faint light along the top edge (fresh: the lit ring does this)
                Rectangle {
                    visible: !root.fresh
                    x: 24 + root.slant * root.slantRef; width: parent.width - 48; y: 1; height: 1
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop { position: 0; color: "transparent" }
                        GradientStop { position: 0.5; color: root.tint(root.cFg, 0.22) }
                        GradientStop { position: 1; color: "transparent" }
                    }
                }
                // A shine sweeps once across the glass as the card lands, at the
                // card's own angle; masked to the outline, under the content.
                Item {
                    id: shine
                    readonly property real pad: Math.ceil(root.slantMax * 800)
                    property real t: -1     // -1 idle, 0..1 sweeping left to right
                    visible: t >= 0
                    x: -pad
                    width: box.width + 2 * pad
                    height: box.height
                    layer.enabled: visible
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: shineMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                    Shape {
                        id: shineMask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: "white"
                            strokeColor: "transparent"
                            PathSvg { path: root.paraInset(shine.pad + root.slant * root.slantRef, 0, box.width, box.height,
                                                           root.slant, box.radius, 1) }
                        }
                    }
                    Rectangle {
                        width: 160
                        height: parent.height * 1.6
                        y: -parent.height * 0.3
                        x: shine.pad - 260 + (box.width + 420) * Math.max(0, shine.t)
                        rotation: Math.atan(root.slant) * 180 / Math.PI
                        gradient: Gradient {
                            orientation: Gradient.Horizontal
                            GradientStop { position: 0; color: "transparent" }
                            GradientStop { position: 0.45; color: root.tint(root.cFg, 0.07) }
                            GradientStop { position: 0.5; color: root.tint(root.cFg, 0.13) }
                            GradientStop { position: 0.55; color: root.tint(root.cFg, 0.07) }
                            GradientStop { position: 1; color: "transparent" }
                        }
                    }
                    SequentialAnimation {
                        id: shineAnim
                        PauseAnimation { duration: 160 }
                        NumberAnimation { target: shine; property: "t"; from: 0; to: 1; duration: 800; easing.type: Easing.InOutSine }
                        ScriptAction { script: shine.t = -1 }
                    }
                    Connections {
                        target: root
                        function onShownChanged() {
                            if (root.shown && root.motion) shineAnim.restart();
                            else { shineAnim.stop(); shine.t = -1; }
                        }
                    }
                }

                // Mouse wheel over the card scrolls the results (the list itself
                // isn't interactive, see `list`); the answer panel scrolls itself.
                // Files: the mouse's Back button goes up a folder
                TapHandler {
                    acceptedButtons: Qt.BackButton
                    onTapped: if (root.mode === "files") root.pathUp()
                }
                WheelHandler {
                    id: listWheel
                    acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                    onWheel: (ev) => {
                        if (!list.visible || list.contentHeight <= list.height) return;
                        const d = ev.pixelDelta.y || ev.angleDelta.y / 120 * 56 * 2;
                        list.contentY = Math.max(0, Math.min(list.contentHeight - list.height, list.contentY - d));
                    }
                }

                // swallow clicks on the card's padding so they don't reach `outside`
                // (widened to take in the lower-left of the lean)
                MouseArea {
                    x: -root.slant * parent.height; y: 0
                    width: parent.width - x; height: parent.height
                    acceptedButtons: Qt.AllButtons
                }

                // Sliding doors (see cycleMode): `pane` holds the live content and
                // `snap` a snapshot of the mode being left; while they slide the
                // stage is masked to the card's outline. It reaches `pad` past the
                // card on each side so rows leaning left aren't cut off.
                Item {
                    id: stage
                    readonly property real pad: Math.ceil(root.slantMax * 800)
                    // card's left edge at the top, in stage coordinates
                    readonly property real edge0: pad + root.slant * root.slantRef
                    x: -pad
                    width: box.width + 2 * pad
                    height: box.height
                    layer.enabled: root.doorOpen
                    layer.effect: MultiEffect {
                        maskEnabled: true
                        maskSource: doorMask
                        maskThresholdMin: 0.5
                        maskSpreadAtMin: 1.0
                    }
                    Shape {
                        id: doorMask
                        anchors.fill: parent
                        visible: false
                        layer.enabled: true
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            fillColor: "white"
                            strokeColor: "transparent"
                            PathSvg { path: root.paraInset(stage.edge0, 0, box.width, box.height, root.slant, box.radius, 1) }
                        }
                    }
                    Item {
                        id: pane
                        width: parent.width
                        height: parent.height
                        x: root.doorOpen ? root.doorStep * box.width * (1 - root.doorT) : 0
                        Column {
                            id: col
                            x: 10 + stage.pad; y: 10
                            width: box.width - 20
                            spacing: 6

                            // search row
                            Item {
                                width: parent.width
                                height: 58
                                Text {
                                    id: glyph
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 14
                                    // Claude mode draws its own robot (below) so it can blink and glance
                                    // Emoji mode holds up the emoji you're on, and hops to each new one
                                    readonly property string pick: root.mode === "emoji" && root.results[root.sel]
                                                                   ? root.results[root.sel].emoji || "" : ""
                                    text: root.mode === "claude" ? "" : root.mode === "calc" ? "\u{F00EC}"
                                          : root.mode === "run" ? "\u{F018D}"
                                          : root.mode === "emoji" ? (pick || "\u{F01F5}") : "\u{F0349}"
                                    width: 26
                                    height: 26
                                    horizontalAlignment: Text.AlignHCenter
                                    verticalAlignment: Text.AlignVCenter
                                    color: root.cTint
                                    font.family: pick ? root.emojiFont : root.glyphFont
                                    font.pixelSize: pick ? 26 : 24
                                    anchors.verticalCenterOffset: bob
                                    onPickChanged: if (pick && root.shown && root.motion && !spin.running) hop.restart()

                                    property real bob: 0

                                    // the robot: antenna, ears, head, eyes with lids, little mouth
                                    Item {
                                        id: robot
                                        visible: root.mode === "claude"
                                        anchors.centerIn: parent
                                        anchors.verticalCenterOffset: 1
                                        width: 24; height: 24
                                        scale: 1.3                // a size up from the other mode icons
                                        property real lid: 0      // 0 open .. 1 shut
                                        property real look: 0     // eyes glance: -1 left .. 1 right
                                        property real talk: 0     // mouth: 0 closed .. 1 open
                                        readonly property bool thinking: root.answering && !root.answer
                                        readonly property bool talking: root.answering && !!root.answer
                                        Behavior on look { enabled: root.motion; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                                        readonly property color ink: "#14161a"
                                        Rectangle { x: 11; y: 1; width: 2; height: 5; color: root.cTint }
                                        Rectangle {
                                            id: antennaBall
                                            x: 9.5; y: -1.5; width: 5; height: 5; radius: 2.5
                                            color: Qt.lighter(root.cTint, 1.25)
                                        }
                                        Rectangle { x: 0; y: 10; width: 2.5; height: 7; radius: 1; color: root.cTint }
                                        Rectangle { x: 21.5; y: 10; width: 2.5; height: 7; radius: 1; color: root.cTint }
                                        Rectangle {
                                            x: 2; y: 5.5; width: 20; height: 16; radius: 5
                                            color: root.cTint
                                            Repeater {
                                                model: 2
                                                Rectangle {
                                                    required property int index
                                                    readonly property real open: 6
                                                    width: 4.5
                                                    height: Math.max(1.2, open * (1 - robot.lid))
                                                    radius: Math.min(2.25, height / 2)
                                                    x: (index ? 11.5 : 4) + robot.look * 1.2
                                                    y: 4 + (open - height) / 2
                                                    color: robot.ink
                                                }
                                            }
                                            Rectangle {
                                                x: 7; width: 6; radius: 0.8; color: robot.ink
                                                height: 1.6 + robot.talk * 2.6
                                                y: 12 - robot.talk * 1.2
                                            }
                                        }
                                    }
                                    Connections {
                                        target: root
                                        function onQueryChanged() {
                                            if (root.shown && root.motion && !spin.running) hop.restart();
                                            if (root.mode === "claude") robot.look = 1;   // peeks at what you're typing
                                        }
                                        function onModeChanged() { if (root.shown && root.motion) { hop.stop(); spin.restart(); } }
                                    }
                                    SequentialAnimation {
                                        id: hop
                                        NumberAnimation { target: glyph; property: "scale"; to: 1.22; duration: 55; easing.type: Easing.OutQuad }
                                        NumberAnimation { target: glyph; property: "scale"; to: 1; duration: 230; easing.type: Easing.OutBack; easing.overshoot: 3 }
                                    }
                                    ParallelAnimation {
                                        id: spin
                                        RotationAnimation { target: glyph; from: -200; to: 0; duration: 380; easing.type: Easing.OutBack; easing.overshoot: 1.4 }
                                        SequentialAnimation {
                                            NumberAnimation { target: glyph; property: "scale"; from: 0.4; to: 1.25; duration: 200; easing.type: Easing.OutQuad }
                                            NumberAnimation { target: glyph; property: "scale"; to: 1; duration: 180; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
                                        }
                                    }
                                    SequentialAnimation {
                                        id: glyphTilt
                                        NumberAnimation { target: glyph; property: "rotation"; to: -18; duration: 60 }
                                        NumberAnimation { target: glyph; property: "rotation"; to: 14; duration: 90 }
                                        NumberAnimation { target: glyph; property: "rotation"; to: 0; duration: 160; easing.type: Easing.OutBack }
                                    }
                                    // Claude (and listening): a gentle bob, and the robot blinks now and then
                                    SequentialAnimation on bob {
                                        running: ring.active && root.shown && root.motion
                                        loops: Animation.Infinite
                                        onRunningChanged: if (!running) glyph.bob = 0
                                        NumberAnimation { to: -2.5; duration: 700; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 1.5; duration: 700; easing.type: Easing.InOutSine }
                                    }
                                    // Thinking: eyes dart side to side and the antenna pulses.
                                    Timer {
                                        running: robot.thinking && root.motion
                                        repeat: true
                                        interval: 260
                                        onTriggered: robot.look = robot.look > 0 ? -1 : 1
                                        onRunningChanged: if (!running) robot.look = 0
                                    }
                                    SequentialAnimation {
                                        running: robot.thinking && root.motion
                                        loops: Animation.Infinite
                                        onRunningChanged: if (!running) antennaBall.scale = 1
                                        NumberAnimation { target: antennaBall; property: "scale"; to: 1.7; duration: 300; easing.type: Easing.OutQuad }
                                        NumberAnimation { target: antennaBall; property: "scale"; to: 1; duration: 300; easing.type: Easing.InQuad }
                                    }
                                    // Talking while the answer streams in.
                                    SequentialAnimation {
                                        running: robot.talking && root.motion
                                        loops: Animation.Infinite
                                        onRunningChanged: if (!running) robot.talk = 0
                                        NumberAnimation { target: robot; property: "talk"; to: 1; duration: 90 }
                                        NumberAnimation { target: robot; property: "talk"; to: 0.2; duration: 110 }
                                        NumberAnimation { target: robot; property: "talk"; to: 0.8; duration: 80 }
                                        NumberAnimation { target: robot; property: "talk"; to: 0; duration: 120 }
                                    }
                                    Timer {
                                        running: root.mode === "claude" && root.shown && root.motion && !root.answering
                                        repeat: true
                                        interval: 2600
                                        onTriggered: {
                                            interval = 1800 + Math.random() * 2600;
                                            const r = Math.random();
                                            if (r < 0.2) doubleBlink.restart();
                                            else if (r < 0.45) robot.look = robot.look ? 0 : (Math.random() < 0.5 ? -1 : 1);
                                            else blinkAnim.restart();
                                        }
                                    }
                                    SequentialAnimation {
                                        id: blinkAnim
                                        NumberAnimation { target: robot; property: "lid"; to: 1; duration: 70; easing.type: Easing.InQuad }
                                        NumberAnimation { target: robot; property: "lid"; to: 0; duration: 120; easing.type: Easing.OutQuad }
                                    }
                                    SequentialAnimation {
                                        id: doubleBlink
                                        NumberAnimation { target: robot; property: "lid"; to: 1; duration: 60 }
                                        NumberAnimation { target: robot; property: "lid"; to: 0; duration: 90 }
                                        PauseAnimation { duration: 90 }
                                        NumberAnimation { target: robot; property: "lid"; to: 1; duration: 60 }
                                        NumberAnimation { target: robot; property: "lid"; to: 0; duration: 110 }
                                    }
                                }
                                TextInput {
                                    id: input
                                    anchors { left: glyph.right; leftMargin: 14; right: chip.left; rightMargin: 8
                                              verticalCenter: parent.verticalCenter }
                                    onTextEdited: root.edited(text)
                                    color: root.cFg
                                    selectionColor: root.cTint
                                    cursorDelegate: Rectangle {
                                        width: 2; radius: 1
                                        color: root.cTint
                                        SequentialAnimation on opacity {
                                            running: root.shown && root.motion
                                            loops: Animation.Infinite
                                            PauseAnimation { duration: 500 }
                                            NumberAnimation { to: 0.15; duration: 220; easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 1; duration: 220; easing.type: Easing.InOutSine }
                                        }
                                    }
                                    font.family: root.uiFont
                                    font.pixelSize: 24
                                    font.weight: root.fresh ? Font.Light : Font.Normal
                                    font.letterSpacing: root.fresh ? -0.4 : -0.2
                                    font.features: { "tnum": 1 }
                                    focus: true
                                    clip: true
                                    Connections {
                                        target: root
                                        function onShownChanged() {
                                            if (root.shown) { input.forceActiveFocus(); input.cursorPosition = input.text.length; }
                                        }
                                    }
                                    Text {
                                        id: hint
                                        anchors.verticalCenter: parent.verticalCenter
                                        visible: !input.text
                                        text: root.listening
                                              ? (root.voxState === "recording" ? "I'm all ears…   Alt+Z to stop, Esc to cancel" : "Thinking about what you said…")
                                              : root.modePlaceholder || root.greeting
                                        Connections {
                                            target: root
                                            function onShownChanged() { if (root.shown && root.motion) hintIn.restart(); }
                                        }
                                        ParallelAnimation {
                                            id: hintIn
                                            NumberAnimation { target: hint; property: "opacity"; from: 0; to: 1; duration: root.mo.effectSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectSlow.c }
                                            NumberAnimation { target: hint; property: "x"; from: 14; to: 0; duration: root.mo.spatialDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialDefault.c }
                                        }
                                        color: root.cMuted
                                        font.family: root.uiFont
                                        font.pixelSize: 19
                                    }
                                    Keys.onPressed: (ev) => {
                                        root.keyboardTakes();
                                        const n = root.results.length;
                                        const ctrl = ev.modifiers & Qt.ControlModifier;
                                        // in an app's recent files (the drawer): ↑/↓ pick, Enter opens, Esc/⇧Tab/← back
                                        if (root.inDrawer) {
                                            const m = root.peek.files.length;
                                            if (ev.key === Qt.Key_Down || (ev.key === Qt.Key_Tab && !ev.modifiers)) root.drawerSel = Math.min(m - 1, root.drawerSel + 1);
                                            else if (ev.key === Qt.Key_Up) root.drawerSel = root.drawerSel - 1;
                                            else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) root.openRecent(root.drawerSel);
                                            else if (ev.key === Qt.Key_Escape || ev.key === Qt.Key_Backtab || ev.key === Qt.Key_Left) root.drawerSel = -1;
                                            else return;
                                            ev.accepted = true;
                                            return;
                                        }
                                        if (ev.key === Qt.Key_Tab && !ev.modifiers && root.mode === "apps" && root.peekVisible
                                            && root.peek.kind === "app" && root.peekItem === root.results[root.sel]) {
                                            root.drawerSel = 0;
                                            ev.accepted = true;
                                            return;
                                        }
                                        if (ev.key === Qt.Key_Escape) { root.listening ? root.cancelVoice() : root.answering ? root.stopAnswer() : root.hide(); }
                                        else if (ev.key === Qt.Key_Z && (ev.modifiers & Qt.AltModifier)) { root.toggleVoice(); }
                                        else if (ev.key === Qt.Key_M && ctrl) { root.toggleSounds(); if (root.mode === "apps" && root.arg) root.refresh(); }
                                        else if (ev.key === Qt.Key_Backspace && !input.text && root.prefix) { root.setQuery(""); }
                                        // Files: Tab in, Shift+Tab (or Backspace right after a slash) up
                                        else if (root.mode === "files" && ev.key === Qt.Key_Tab && !ev.modifiers) { root.pathInto(); }
                                        else if (root.mode === "files" && ev.key === Qt.Key_Backtab) { root.pathUp(); }
                                        else if (root.mode === "files" && ev.key === Qt.Key_Backspace && !ev.modifiers
                                                 && input.text.endsWith("/") && input.cursorPosition === input.text.length
                                                 && input.text !== "/" && input.text !== "~/") { root.pathUp(); }
                                        // with the box empty there's no cursor to move: step through the modes
                                        else if ((ev.key === Qt.Key_Left || ev.key === Qt.Key_Right) && !input.text
                                                 && !ev.modifiers && !root.listening && !root.answering) {
                                            root.cycleMode(ev.key === Qt.Key_Right ? 1 : -1);
                                        }
                                        else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { root.activate(root.sel, !!(ev.modifiers & Qt.ShiftModifier)); }
                                        else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab || (ctrl && (ev.key === Qt.Key_J || ev.key === Qt.Key_N))) {
                                            if (n) root.sel = (root.sel + 1) % n;
                                        } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab || (ctrl && (ev.key === Qt.Key_K || ev.key === Qt.Key_P))) {
                                            if (n) root.sel = root.sel < 0 ? n - 1 : (root.sel - 1 + n) % n;
                                        } else if (ev.key === Qt.Key_PageDown) {
                                            if (n) root.sel = Math.min(n - 1, root.sel + root.maxRows - 1);
                                        } else if (ev.key === Qt.Key_PageUp) {
                                            if (n) root.sel = Math.max(0, root.sel - root.maxRows + 1);
                                        } else return;
                                        ev.accepted = true;
                                    }
                                }
                                Rectangle {
                                    id: chip
                                    readonly property bool voice: root.listening || !!root.voiceNote
                                    anchors { right: mic.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                    visible: voice || root.copied || root.mode !== "apps"
                                    width: visible ? chipText.implicitWidth + 22 : 0
                                    height: 28
                                    radius: 14
                                    color: chip.voice ? root.tint(root.cRec, 0.22) : root.tint(root.cTint, 0.22)
                                    // pops in when a mode starts
                                    scale: visible ? 1 : 0.6
                                    Behavior on scale {
                                        enabled: root.motion
                                        NumberAnimation { duration: root.mo.spatialFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialFast.c }
                                    }
                                    Text {
                                        id: chipText
                                        anchors.centerIn: parent
                                        text: root.listening ? (root.voxState === "recording" ? "Listening" : "Transcribing")
                                              : root.copied ? "Copied \u2713"
                                              : root.voiceNote ? root.voiceNote
                                              : ({ claude: "Ask Claude", calc: "Calculator", run: "Run", emoji: "Emoji",
                                                   windows: "Windows", sessions: "Claude Sessions", files: "Files" })[root.mode] || ""
                                        color: chip.voice ? root.cRec : root.cTint
                                        font.family: root.uiFont
                                        font.pixelSize: 14
                                        font.weight: Font.DemiBold
                                    }
                                }
                                // mic: click or Alt+Z; breathes red while recording
                                Rectangle {
                                    id: mic
                                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                    visible: root.hasVoice
                                    width: visible ? 34 : 0
                                    height: 34
                                    radius: 17
                                    color: root.listening ? root.tint(root.cRec, 0.25)
                                           : micArea.containsMouse ? root.tint(root.cFg, 0.08) : "transparent"
                                    // level bars replace the mic while you speak
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 3
                                        visible: root.listening && root.voxState === "recording" && root.motion
                                        Repeater {
                                            model: 5
                                            Rectangle {
                                                required property int index
                                                readonly property real shape: [0.55, 0.85, 1, 0.8, 0.5][index]
                                                width: 3; radius: 1.5
                                                anchors.verticalCenter: parent.verticalCenter
                                                height: 4 + 18 * Math.min(1, root.micLevel * shape * (0.8 + 0.4 * Math.random()))
                                                color: root.cRec
                                                Behavior on height { NumberAnimation { duration: 70; easing.type: Easing.OutQuad } }
                                            }
                                        }
                                    }
                                    Text {
                                        id: micGlyph
                                        visible: !(root.listening && root.voxState === "recording" && root.motion)
                                        anchors.centerIn: parent
                                        text: root.listening && root.voxState !== "recording" ? "\u{F051F}" : "\u{F036C}"
                                        color: root.listening ? root.cRec : root.cMuted
                                        font.family: root.glyphFont
                                        font.pixelSize: 20
                                        SequentialAnimation on opacity {
                                            running: root.listening && root.voxState === "recording"
                                            loops: Animation.Infinite
                                            onRunningChanged: if (!running) micGlyph.opacity = 1
                                            NumberAnimation { to: 0.35; duration: 600; easing.type: Easing.InOutSine }
                                            NumberAnimation { to: 1; duration: 600; easing.type: Easing.InOutSine }
                                        }
                                    }
                                    MouseArea {
                                        id: micArea
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        onClicked: { root.toggleVoice(); input.forceActiveFocus(); }
                                    }
                                }
                            }

                            Rectangle {
                                id: sep
                                width: parent.width; height: 1
                                transform: Translate { x: box.leanAt(col.y + sep.y) }
                                visible: (list.visible && list.count > 0) || shrug.visible || answerPanel.visible
                                color: root.tint(root.cFg, 0.08)
                            }

                            // Ask Claude: the answer streams in here
                            Item {
                                id: answerPanel
                                width: parent.width
                                transform: Translate { x: box.leanAt(col.y + answerPanel.y + answerPanel.height / 2) }
                                visible: root.answerShown
                                clip: true
                                height: !visible ? 0 : thinker.visible ? 58 : skeleton.visible ? 78
                                      : errLine.visible ? 46 : Math.min(answerCol.height, 340) + 24
                                Behavior on height { enabled: root.motion; NumberAnimation { duration: root.mo.smoothDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.smoothDefault.c } }

                                // waiting for the first words (fresh): the card's own shape thinking.
                                // A small parallelogram swings its lean from one side to the other
                                // on a spring, its corners rounding as it passes upright, breathing
                                // in the mode's colour; beside it "Thinking" and three slanted
                                // ticks that light in turn.
                                Item {
                                    id: thinker
                                    visible: root.fresh && root.answering && !root.answer
                                    x: 22
                                    width: parent.width - 44; height: parent.height
                                    property real k: 0.32         // the shape's lean, swinging -0.32 .. 0.32
                                    property real breath: 1
                                    SequentialAnimation on k {
                                        running: thinker.visible && root.motion
                                        loops: Animation.Infinite
                                        onRunningChanged: if (!running) thinker.k = 0.32
                                        NumberAnimation { to: -0.32; duration: root.mo.spatialSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialSlow.c }
                                        PauseAnimation { duration: 140 }
                                        NumberAnimation { to: 0.32; duration: root.mo.spatialSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialSlow.c }
                                        PauseAnimation { duration: 140 }
                                    }
                                    SequentialAnimation on breath {
                                        running: thinker.visible && root.motion
                                        loops: Animation.Infinite
                                        onRunningChanged: if (!running) thinker.breath = 1
                                        NumberAnimation { to: 1.08; duration: 560; easing.type: Easing.InOutSine }
                                        NumberAnimation { to: 0.9; duration: 560; easing.type: Easing.InOutSine }
                                    }
                                    Shape {
                                        id: thinkShape
                                        readonly property real h: 24
                                        readonly property real w: 18
                                        // rounder as it passes upright, sharper at full lean
                                        readonly property real r: 3 + 5 * (1 - Math.min(1, Math.abs(thinker.k) / 0.32))
                                        width: 40; height: 40
                                        anchors.verticalCenter: parent.verticalCenter
                                        scale: thinker.breath
                                        preferredRendererType: Shape.CurveRenderer
                                        ShapePath {   // soft glow
                                            fillColor: "transparent"
                                            strokeWidth: 4
                                            strokeColor: root.tint(root.cTint, 0.18)
                                            PathSvg { path: root.paraPath(20 - thinkShape.w / 2 + thinker.k * thinkShape.h / 2 - 2, 6,
                                                                          thinkShape.w + 4, thinkShape.h + 4, thinker.k, thinkShape.r + 2) }
                                        }
                                        ShapePath {
                                            strokeWidth: 1
                                            strokeColor: Qt.lighter(root.cTint, 1.3)
                                            fillGradient: LinearGradient {
                                                x1: 0; y1: 8; x2: 0; y2: 32
                                                GradientStop { position: 0; color: Qt.lighter(root.cTint, 1.25) }
                                                GradientStop { position: 1; color: root.tint(root.cTint, 0.55) }
                                            }
                                            PathSvg { path: root.paraPath(20 - thinkShape.w / 2 + thinker.k * thinkShape.h / 2, 8,
                                                                          thinkShape.w, thinkShape.h, thinker.k, thinkShape.r) }
                                        }
                                    }
                                    Text {
                                        id: thinkText
                                        anchors { left: thinkShape.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                        text: root.searching ? "Searching the web" : "Thinking"
                                        color: root.cMuted
                                        font.family: root.uiFont
                                        font.pixelSize: 15
                                    }
                                    Row {
                                        anchors { left: thinkText.right; leftMargin: 8; verticalCenter: parent.verticalCenter
                                                  verticalCenterOffset: 3 }
                                        spacing: 4
                                        Repeater {
                                            model: 3
                                            Rectangle {
                                                id: thinkTick
                                                required property int index
                                                width: 4; height: 8; radius: 1
                                                antialiasing: true
                                                color: root.cTint
                                                opacity: 0.25
                                                transform: Matrix4x4 { matrix: Qt.matrix4x4(1, -0.32, 0, 0.32 * 4, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1) }
                                                SequentialAnimation on opacity {
                                                    running: thinker.visible && root.motion
                                                    loops: Animation.Infinite
                                                    onRunningChanged: if (!running) thinkTick.opacity = 0.25
                                                    PauseAnimation { duration: thinkTick.index * 160 }
                                                    NumberAnimation { to: 1; duration: 220; easing.type: Easing.OutQuad }
                                                    NumberAnimation { to: 0.25; duration: 420; easing.type: Easing.InQuad }
                                                    PauseAnimation { duration: (2 - thinkTick.index) * 160 + 200 }
                                                }
                                            }
                                        }
                                    }
                                }
                                // waiting for the first words (classic): shimmering placeholder lines
                                Column {
                                    id: skeleton
                                    visible: !root.fresh && root.answering && !root.answer
                                    x: 18; y: 16
                                    spacing: 11
                                    Repeater {
                                        model: [0.9, 0.74, 0.48]
                                        Rectangle {
                                            required property var modelData
                                            required property int index
                                            width: (answerPanel.width - 36) * modelData
                                            height: 11; radius: 5.5
                                            color: root.tint(root.cFg, 0.07)
                                            clip: true
                                            Rectangle {
                                                width: 140; height: parent.height
                                                gradient: Gradient {
                                                    orientation: Gradient.Horizontal
                                                    GradientStop { position: 0; color: "transparent" }
                                                    GradientStop { position: 0.5; color: root.tint(root.cTint, 0.38) }
                                                    GradientStop { position: 1; color: "transparent" }
                                                }
                                                NumberAnimation on x {
                                                    running: skeleton.visible && root.motion
                                                    loops: Animation.Infinite
                                                    from: -140 - index * 60; to: answerPanel.width
                                                    duration: 1100
                                                    easing.type: Easing.InOutSine
                                                }
                                            }
                                        }
                                    }
                                }

                                Row {
                                    id: errLine
                                    visible: !!root.answerErr && !root.answer
                                    x: 18; anchors.verticalCenter: parent.verticalCenter
                                    spacing: 10
                                    Text { text: "\u{F0028}"; color: root.cMuted; font.family: root.glyphFont; font.pixelSize: 18 }
                                    Text { text: root.answerErr; color: root.cMuted; font.family: root.uiFont; font.pixelSize: 15 }
                                }

                                Flickable {
                                    id: answerFlick
                                    visible: !!root.answer
                                    x: 20; y: 12
                                    width: parent.width - 40
                                    height: Math.min(answerCol.height, 340)
                                    contentHeight: answerCol.height
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    interactive: contentHeight > height
                                    Column {
                                        id: answerCol
                                        width: answerFlick.width
                                        spacing: 6
                                        TextEdit {
                                            id: answerText
                                            width: parent.width
                                            readOnly: true
                                            selectByMouse: true
                                            wrapMode: TextEdit.Wrap
                                            textFormat: TextEdit.MarkdownText
                                            text: root.answer
                                            color: root.cFg
                                            selectionColor: root.cTint
                                            font.family: root.uiFont
                                            font.pixelSize: 16
                                            onLinkActivated: (link) => Qt.openUrlExternally(link)
                                            // follow the text as it streams in
                                            onTextChanged: if (root.answering) Qt.callLater(() => answerFlick.contentY =
                                                Math.max(0, answerFlick.contentHeight - answerFlick.height))
                                        }
                                        // typing dots while more is coming
                                        Row {
                                            visible: root.answering
                                            spacing: 5
                                            height: visible ? 10 : 0
                                            Repeater {
                                                model: 3
                                                Rectangle {
                                                    required property int index
                                                    width: 6; height: 6; radius: 3
                                                    color: root.cTint
                                                    SequentialAnimation on opacity {
                                                        running: root.answering && root.motion
                                                        loops: Animation.Infinite
                                                        PauseAnimation { duration: index * 140 }
                                                        NumberAnimation { to: 0.2; duration: 280 }
                                                        NumberAnimation { to: 1; duration: 280 }
                                                        PauseAnimation { duration: (2 - index) * 140 }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }

                            // nothing matched
                            Item {
                                id: shrug
                                width: parent.width
                                transform: Translate { x: box.leanAt(col.y + shrug.y + shrug.height / 2) }
                                height: visible ? 56 : 0
                                visible: root.mode === "apps" && !!root.arg && root.results.length === 0
                                onVisibleChanged: if (visible && root.motion) shrugIn.restart()
                                Row {
                                    id: shrugRow
                                    anchors.verticalCenter: parent.verticalCenter
                                    x: 18
                                    spacing: 14
                                    transform: Translate { id: shrugShift }
                                    Text {
                                        text: "\u00AF\\_(\u30C4)_/\u00AF"
                                        color: root.cTint
                                        font.pixelSize: 18
                                    }
                                    Text {
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Nothing by that name.  Start with  ?  and Claude can have a go."
                                        color: root.cMuted
                                        font.family: root.uiFont
                                        font.pixelSize: 15
                                    }
                                }
                                ParallelAnimation {
                                    id: shrugIn
                                    NumberAnimation { target: shrugRow; property: "opacity"; from: 0; to: 1; duration: root.mo.effectDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectDefault.c }
                                    NumberAnimation { target: shrugShift; property: "y"; from: 8; to: 0; duration: root.mo.spatialDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialDefault.c }
                                }
                            }

                            ListView {
                                id: list
                                // Rows shift left along the lean, so the view is widened by
                                // `pad` each side (its clip would cut them off) and rows sit
                                // `pad` in; rowLean() is a row's shift at its centre.
                                readonly property real pad: Math.ceil(root.slantMax * 800)
                                function rowLean(y, h) { return pad + box.leanAt(col.y + list.y + y - list.contentY + h / 2); }
                                x: -pad
                                width: parent.width + 2 * pad
                                // Not a drag area: it reaches `pad` past the card, and as a
                                // Flickable it took presses there, so a click just beside
                                // the card didn't close the launcher. The wheel scrolls it
                                // through `listWheel` on the card instead.
                                interactive: false
                                visible: !root.answerShown
                                // at most maxRows rows tall; longer lists (all apps A–Z) scroll
                                height: visible ? Math.min(contentHeight, root.maxRows * 56) : 0
                                boundsBehavior: Flickable.StopAtBounds
                                clip: true
                                model: root.results
                                currentIndex: root.sel
                                // keep the selected row in view when the keys move it
                                Connections {
                                    target: root
                                    function onSelChanged() { if (root.sel >= 0) list.positionViewAtIndex(root.sel, ListView.Contain); }
                                    function onResultsChanged() { list.positionViewAtBeginning(); }
                                }
                                // The highlight is moved by hand so it can overshoot a little.
                                highlightFollowsCurrentItem: false
                                highlight: Item {
                                    id: hl
                                    opacity: root.launched || !list.currentItem ? 0 : 1    // its flung copy takes over
                                    width: list.width - 2 * list.pad
                                    // Stretchy: the leading edge races to the new row and the trailing
                                    // edge follows, so it stretches toward the move and snaps back.
                                    readonly property real tTop: list.currentItem ? list.currentItem.y + (list.currentItem.headH || 0) : 0
                                    readonly property real tBot: list.currentItem ? list.currentItem.y + list.currentItem.height : 56
                                    property real eTop: 0
                                    property real eBot: 56
                                    property bool down: true
                                    function sync() {
                                        down = tTop >= eTop;
                                        eTop = tTop;
                                        eBot = tBot;
                                    }
                                    onTTopChanged: sync()
                                    onTBotChanged: sync()
                                    Component.onCompleted: { eTop = tTop; eBot = tBot; }
                                    y: eTop
                                    height: Math.max(8, eBot - eTop)
                                    transform: Translate { x: list.rowLean(hl.y, hl.height) }
                                    Behavior on eTop {
                                        enabled: root.motion && root.shown
                                        NumberAnimation { duration: hl.down ? root.mo.spatialDefault.d : root.mo.smoothFast.d
                                                          easing.type: Easing.BezierSpline
                                                          easing.bezierCurve: hl.down ? root.mo.spatialDefault.c : root.mo.smoothFast.c }
                                    }
                                    Behavior on eBot {
                                        enabled: root.motion && root.shown
                                        NumberAnimation { duration: hl.down ? root.mo.smoothFast.d : root.mo.spatialDefault.d
                                                          easing.type: Easing.BezierSpline
                                                          easing.bezierCurve: hl.down ? root.mo.smoothFast.c : root.mo.spatialDefault.c }
                                    }
                                    // a little parallelogram of its own, on the card's lean
                                    // fresh: inset a little, a faint glow round it, lit along its top
                                    readonly property real inset: root.fresh ? 4 : 0
                                    function pill(dd) {
                                        const i = hl.inset + dd;
                                        return root.paraPath(root.slant * hl.height / 2 + i, i,
                                                             hl.width - root.slant * hl.height - 2 * i, hl.height - 2 * i,
                                                             root.slant, (root.fresh ? 14 : 12) - dd);
                                    }
                                    Repeater {
                                        model: root.fresh ? 3 : 0
                                        Shape {
                                            required property int index
                                            anchors.fill: parent
                                            preferredRendererType: Shape.CurveRenderer
                                            ShapePath {
                                                fillColor: "transparent"
                                                strokeWidth: 3
                                                strokeColor: root.tint(root.cTint, 0.11 - index * 0.03)
                                                PathSvg { path: hl.pill(-(index * 3 + 1.5)) }
                                            }
                                        }
                                    }
                                    Shape {
                                        anchors.fill: parent
                                        preferredRendererType: Shape.CurveRenderer
                                        ShapePath {
                                            strokeWidth: 1
                                            strokeColor: root.tint(root.cTint, root.fresh ? 0.45 : 0.18)
                                            fillGradient: LinearGradient {
                                                x1: 0; y1: 0; x2: hl.width; y2: 0
                                                GradientStop { position: 0; color: root.tint(root.cTint, root.fresh ? 0.36 : 0.26) }
                                                GradientStop { position: 1; color: root.tint(root.cTint, root.fresh ? 0.12 : 0.07) }
                                            }
                                            PathSvg { path: hl.pill(0.5) }
                                        }
                                        ShapePath {
                                            strokeColor: "transparent"
                                            fillRule: ShapePath.OddEvenFill
                                            fillGradient: LinearGradient {
                                                x1: 0; y1: 0; x2: 0; y2: hl.height
                                                GradientStop { position: 0; color: root.fresh ? root.tint(root.cFg, 0.30) : "transparent" }
                                                GradientStop { position: 0.5; color: "transparent" }
                                            }
                                            PathSvg { path: root.fresh ? hl.pill(1) + " " + hl.pill(2) : "" }
                                        }
                                    }
                                    Rectangle {
                                        visible: !root.fresh
                                        width: 3; height: 24; radius: 2
                                        x: 5; anchors.verticalCenter: parent.verticalCenter
                                        rotation: Math.atan(root.slant) * 180 / Math.PI
                                        color: root.cTint
                                    }
                                }
                                // during a door the card resizes on the door's timing, in step with it
                                Behavior on height {
                                    NumberAnimation {
                                        duration: root.doorOpen ? doorAnim.duration : root.mo.smoothFast.d
                                        easing.type: root.doorOpen ? Easing.OutQuart : Easing.BezierSpline
                                        easing.bezierCurve: root.mo.smoothFast.c
                                    }
                                }

                                delegate: Item {
                                    id: row
                                    required property var modelData
                                    required property int index
                                    readonly property bool current: index === root.sel
                                    onCurrentChanged: if (current && root.shown && root.motion) wiggle.restart()
                                    SequentialAnimation {
                                        id: wiggle
                                        NumberAnimation { target: iconBox; property: "rotation"; to: -9; duration: 70; easing.type: Easing.OutQuad }
                                        NumberAnimation { target: iconBox; property: "rotation"; to: 6; duration: 90; easing.type: Easing.InOutQuad }
                                        NumberAnimation { target: iconBox; property: "rotation"; to: 0; duration: 140; easing.type: Easing.OutBack }
                                    }
                                    width: list.width - 2 * list.pad
                                    // the calculator answer gets a big row of its own
                                    readonly property bool hero: (!!row.modelData.calc && !!root.calcOut)
                                                               || (!!row.modelData.weather && !!root.weather && root.weather.kind === "weather")
                                    // pinned most-used apps are compact: smaller icon and title, no subtitle
                                    readonly property bool compact: !!row.modelData.pinned || !!row.modelData.child
                                    // matched letters are marked where the title is something that
                                    // was searched for, not the typed text itself (ask, calc, and
                                    // the typed command in Run, flagged `literal`)
                                    readonly property bool marked: !!root.hlQuery && !row.modelData.literal && !row.modelData.calc && !row.modelData.weather
                                                                   && !row.modelData.claudeAsk && root.mode !== "claude"
                                    readonly property string action: root.enterLabel(row.modelData)
                                    readonly property bool chip: row.current && !!row.action
                                    // fresh: a header strip above a section's first row for its caption
                                    // (classic shows the caption at the row's right, under a divider)
                                    readonly property real headH: root.fresh && !!row.modelData.caption ? 24 : 0
                                    height: hero ? 86 : (compact ? 42 : 56) + headH

                                    // rows cascade in: a quick fade and slide, a little later each
                                    opacity: root.motion ? 0 : 1
                                    transform: [
                                        Translate { id: rowShift; x: root.motion ? 10 : 0 },
                                        Translate { x: list.rowLean(row.y, row.height) }
                                    ]
                                    // only the first screenful cascades; rows scrolled into view just appear
                                    Component.onCompleted: {
                                        if (root.motion && row.index < root.maxRows && list.contentY < 1) cascade.start();
                                        else { row.opacity = 1; rowShift.x = 0; }
                                    }
                                    ParallelAnimation {
                                        id: cascade
                                        SequentialAnimation {
                                            PauseAnimation { duration: Math.min(row.index, 7) * 18 }
                                            NumberAnimation { target: row; property: "opacity"; to: 1; duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c }
                                        }
                                        SequentialAnimation {
                                            PauseAnimation { duration: Math.min(row.index, 7) * 18 }
                                            NumberAnimation { target: rowShift; property: "x"; to: 0; duration: root.mo.smoothDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.smoothDefault.c }
                                        }
                                    }

                                    MouseArea {
                                        anchors.fill: parent
                                        id: rowMouse
                                        hoverEnabled: true
                                        onEntered: if (root.pointerMoved(rowMouse, rowMouse.mouseX, rowMouse.mouseY)) root.sel = row.index
                                        onPositionChanged: (mouse) => { if (root.pointerMoved(rowMouse, mouse.x, mouse.y)) root.sel = row.index; }
                                        onClicked: { root.sel = row.index; root.activate(row.index); }
                                    }
                                    // What Enter does, on the selected row: a little parallelogram
                                    // chip that slides in from the right with the highlight.
                                    Item {
                                        id: actChip
                                        anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter
                                                  verticalCenterOffset: row.headH / 2 }
                                        width: actRow.implicitWidth + 20
                                        height: 24
                                        visible: !!row.action && opacity > 0
                                        opacity: row.chip ? 1 : 0
                                        transform: Translate { id: actShift; x: row.chip ? 0 : 12 }
                                        Behavior on opacity { enabled: root.motion; NumberAnimation { duration: root.mo.effectDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectDefault.c } }
                                                Connections {
                                            target: row
                                            function onChipChanged() {
                                                if (!root.motion) return;
                                                actSlide.to = row.chip ? 0 : 12;
                                                actSlide.restart();
                                            }
                                        }
                                        NumberAnimation { id: actSlide; target: actShift; property: "x"; duration: root.mo.spatialFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialFast.c }
                                        Shape {
                                            anchors.fill: parent
                                            preferredRendererType: Shape.CurveRenderer
                                            ShapePath {
                                                fillColor: root.tint(root.cTint, 0.22)
                                                strokeColor: root.tint(root.cTint, 0.4)
                                                strokeWidth: 1
                                                PathSvg {
                                                    path: root.paraPath(root.slant * actChip.height / 2 + 0.5, 0.5,
                                                                        actChip.width - root.slant * actChip.height - 1, actChip.height - 1,
                                                                        root.slant, 6)
                                                }
                                            }
                                        }
                                        Row {
                                            id: actRow
                                            anchors.centerIn: parent
                                            spacing: 5
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: "\u21B5"
                                                color: Qt.lighter(root.cTint, 1.3)
                                                font.family: root.uiFont
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: row.action
                                                color: Qt.lighter(root.cTint, 1.3)
                                                font.family: root.uiFont
                                                font.pixelSize: 12
                                                font.weight: Font.DemiBold
                                            }
                                        }
                                    }
                                    // divider between the pinned most-used apps and A–Z
                                    Rectangle {
                                        visible: !!row.modelData.divider && !root.fresh
                                        x: 16; width: parent.width - 32; height: 1
                                        color: root.fresh ? "transparent" : root.tint(root.cFg, 0.16)
                                        // fresh: fades out at both ends
                                        gradient: root.fresh ? fadeLine : null
                                        Gradient {
                                            id: fadeLine
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: "transparent" }
                                            GradientStop { position: 0.5; color: root.tint(root.cFg, 0.16) }
                                            GradientStop { position: 1; color: "transparent" }
                                        }
                                    }
                                    // "Most used" / "All apps", small and muted at the right of a section's first row
                                    Text {
                                        visible: !!row.modelData.caption && !root.fresh
                                        opacity: row.chip ? 0 : 1      // the chip takes its place on the selected row
                                        Behavior on opacity { enabled: root.motion; NumberAnimation { duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c } }
                                        anchors { right: parent.right; rightMargin: 18; verticalCenter: parent.verticalCenter }
                                        text: (row.modelData.caption || "").toUpperCase()
                                        color: root.cMuted
                                        opacity: 0.75
                                        font.family: root.uiFont
                                        font.pixelSize: 10
                                        font.weight: Font.DemiBold
                                        font.letterSpacing: 1.2
                                    }
                                    Item {
                                        visible: row.headH > 0
                                        x: 18; y: 4
                                        width: parent.width - 36; height: row.headH - 6
                                        // a small slanted accent, the caption, then a rule fading out
                                        Shape {
                                            id: headMark
                                            width: 10; height: 10
                                            anchors.verticalCenter: parent.verticalCenter
                                            preferredRendererType: Shape.CurveRenderer
                                            ShapePath {
                                                fillColor: root.tint(root.cTint, 0.8)
                                                strokeColor: "transparent"
                                                PathSvg { path: root.paraPath(3, 0, 5, 10, 0.3, 1) }
                                            }
                                        }
                                        Text {
                                            id: headText
                                            anchors { left: headMark.right; leftMargin: 6; verticalCenter: parent.verticalCenter }
                                            text: (row.modelData.caption || "").toUpperCase()
                                            color: root.cMuted
                                            font.family: root.uiFont
                                            font.pixelSize: 10
                                            font.weight: Font.DemiBold
                                            font.letterSpacing: 1.4
                                        }
                                        Rectangle {
                                            anchors { left: headText.right; leftMargin: 10; right: parent.right
                                                      verticalCenter: parent.verticalCenter }
                                            height: 1
                                            gradient: Gradient {
                                                orientation: Gradient.Horizontal
                                                GradientStop { position: 0; color: root.tint(root.cFg, 0.30) }
                                                GradientStop { position: 0.55; color: root.tint(root.cFg, 0.10) }
                                                GradientStop { position: 1; color: "transparent" }
                                            }
                                        }
                                    }
                                    Item {
                                        id: iconBox
                                        x: row.modelData.child ? 48 : row.compact ? 20 : 16
                                        width: row.compact ? 26 : 34; height: width
                                        anchors.verticalCenter: parent.verticalCenter
                                        anchors.verticalCenterOffset: row.headH / 2
                                        // the selected icon pops up a little and wiggles; it leaps when launched
                                        scale: row.current ? (root.launched ? 1.45 : 1.14) : 1
                                        Behavior on scale {
                                            enabled: root.motion
                                            NumberAnimation { duration: root.mo.spatialFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialFast.c }
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !!row.modelData.emoji
                                            text: row.modelData.emoji || ""
                                            font.family: root.emojiFont
                                            font.pixelSize: 26
                                        }
                                        IconImage {
                                            anchors.fill: parent
                                            visible: !!row.modelData.icon
                                            source: !row.modelData.icon ? ""
                                                    : row.modelData.icon.startsWith("/") ? "file://" + row.modelData.icon
                                                    : Quickshell.iconPath(row.modelData.icon, "application-x-executable")
                                            // Not asynchronous: theme icons loaded on the pixmap reader
                                            // thread come back as the generic fallback (and log "Cannot
                                            // create children for a parent that is in a different thread").
                                            // Eight cached 34px icons load fast enough on the GUI thread.
                                        }
                                        Text {
                                            anchors.centerIn: parent
                                            visible: !row.modelData.icon && !row.modelData.emoji
                                            text: row.modelData.glyph || ""
                                            color: row.modelData.swatch || (row.modelData.accent || row.modelData.past ? root.cTint : root.cFg)
                                            font.family: root.glyphFont
                                            font.pixelSize: 24
                                        }
                                    }
                                    Column {
                                        anchors { left: iconBox.right; leftMargin: row.compact ? 18 : 14
                                                  right: parent.right
                                                  rightMargin: row.chip ? actChip.width + 26 : row.modelData.caption && !root.fresh ? 110 : 16
                                                  verticalCenter: parent.verticalCenter; verticalCenterOffset: row.headH / 2 }
                                        spacing: 1
                                        Text {
                                            width: parent.width
                                            id: titleText
                                            textFormat: row.marked ? Text.StyledText : Text.PlainText
                                            text: row.marked ? root.markup(row.modelData.title, root.hlQuery) : row.modelData.title
                                            color: row.hero ? Qt.lighter(root.cTint, 1.25) : root.cFg
                                            font.family: root.uiFont
                                            font.pixelSize: row.hero ? 36 : row.compact ? 15 : 17
                                            font.weight: row.current || row.hero ? Font.DemiBold : root.fresh ? Font.Medium : Font.Normal
                                            font.letterSpacing: row.hero ? -0.6 : 0
                                            transformOrigin: Item.Left
                                            // a new answer pops
                                            Connections {
                                                target: root
                                                function onCalcOutChanged() { if (row.hero && root.motion) calcPop.restart(); }
                                            }
                                            SequentialAnimation {
                                                id: calcPop
                                                NumberAnimation { target: titleText; property: "scale"; to: 1.08; duration: 70; easing.type: Easing.OutQuad }
                                                NumberAnimation { target: titleText; property: "scale"; to: 1; duration: 220; easing.type: Easing.OutBack; easing.overshoot: 2.5 }
                                            }
                                            font.features: { "tnum": 1 }
                                            elide: Text.ElideRight
                                        }
                                        Text {
                                            width: parent.width
                                            visible: !!row.modelData.sub
                                            text: row.modelData.sub || ""
                                            color: root.cMuted
                                            opacity: root.fresh ? 0.85 : 1
                                            font.family: root.uiFont
                                            font.pixelSize: root.fresh ? 12 : 13
                                            elide: Text.ElideRight
                                        }
                                    }
                                }
                            }

                            // footer: what the keys do right now
                            Item {
                                id: footer
                                width: parent.width
                                height: 34
                                transform: Translate { x: box.leanAt(col.y + footer.y + footer.height / 2) }
                                Rectangle {
                                    width: parent.width; height: 1
                                    color: root.fresh ? "transparent" : root.tint(root.cFg, 0.07)
                                    gradient: root.fresh ? footLine : null
                                    Gradient {
                                        id: footLine
                                        orientation: Gradient.Horizontal
                                        GradientStop { position: 0; color: "transparent" }
                                        GradientStop { position: 0.5; color: root.tint(root.cFg, 0.08) }
                                        GradientStop { position: 1; color: "transparent" }
                                    }
                                }
                                Row {
                                    x: 8 + modeDots.width + 12   // after the mode dots (on the stage)
                                    anchors.verticalCenter: parent.verticalCenter; anchors.verticalCenterOffset: 3
                                    spacing: 7
                                    Text {
                                        text: root.footerLeft
                                        color: root.cMuted
                                        // fresh: the version line recedes; counts and states stay as they are
                                        opacity: root.fresh && root.footerLeft.startsWith("agent-kit") ? 0.45 : 1
                                        font.family: root.uiFont
                                        font.pixelSize: 13
                                    }
                                }
                                // Lock / Sleep / Shut down / Restart (apps mode; see power())
                                Row {
                                    id: powerRow
                                    visible: root.powerShown
                                    anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter
                                              verticalCenterOffset: 3 }
                                    spacing: 2
                                    Rectangle {   // divider from the key hints
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 1; height: 16
                                        color: root.tint(root.cFg, 0.12)
                                    }
                                    Item { width: 6; height: 1 }
                                    Repeater {
                                        model: root.powerActions
                                        Rectangle {
                                            id: pbtn
                                            required property var modelData
                                            required property int index
                                            readonly property bool armed: root.powerArmed === modelData.kind
                                            anchors.verticalCenter: parent.verticalCenter
                                            width: 28; height: 26; radius: 7
                                            color: armed ? root.tint(root.cRec, 0.35)
                                                 : pArea.containsMouse ? root.tint(root.cFg, 0.10) : "transparent"
                                            border.width: armed ? 1 : 0
                                            border.color: root.cRec
                                            Behavior on color { enabled: root.motion; ColorAnimation { duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c } }
                                            IconImage {
                                                anchors.centerIn: parent
                                                implicitSize: 18
                                                source: Quickshell.iconPath(pbtn.modelData.icon, "system-shutdown")
                                                opacity: pbtn.armed || pArea.containsMouse ? 1 : 0.85   // 0.38 (2.19.0) was too faint to read
                                            }
                                            // armed: a gentle pulse until the 3 s run out
                                            SequentialAnimation on scale {
                                                running: pbtn.armed && root.motion
                                                loops: Animation.Infinite
                                                onRunningChanged: if (!running) pbtn.scale = 1
                                                NumberAnimation { to: 1.08; duration: 300; easing.type: Easing.OutQuad }
                                                NumberAnimation { to: 1; duration: 300; easing.type: Easing.InQuad }
                                            }
                                            // tooltip: a small bubble above the button after a short hover.
                                            // The last one aligns right so it stays inside the card.
                                            Rectangle {
                                                id: tip
                                                readonly property bool on: tipDelay.done && pArea.containsMouse && !pbtn.armed
                                                z: 10
                                                width: tipText.implicitWidth + 16
                                                height: 22
                                                radius: 5
                                                x: pbtn.index === root.powerActions.length - 1 ? pbtn.width - width
                                                                                               : (pbtn.width - width) / 2
                                                y: -height - 6 + (on ? 0 : 4)
                                                color: Qt.rgba(0.04, 0.05, 0.06, 0.95)
                                                border.width: 1
                                                border.color: root.tint(root.cFg, 0.14)
                                                opacity: on ? 1 : 0
                                                visible: opacity > 0
                                                Behavior on opacity { enabled: root.motion; NumberAnimation { duration: root.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectFast.c } }
                                                Behavior on y { enabled: root.motion; NumberAnimation { duration: root.mo.smoothDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.smoothDefault.c } }
                                                Text {
                                                    id: tipText
                                                    anchors.centerIn: parent
                                                    text: pbtn.modelData.label
                                                    color: root.cFg
                                                    font.family: root.uiFont
                                                    font.pixelSize: 12
                                                }
                                                Timer {
                                                    id: tipDelay
                                                    property bool done: false
                                                    interval: 350
                                                    onTriggered: done = true
                                                }
                                            }
                                            MouseArea {
                                                id: pArea
                                                anchors.fill: parent
                                                hoverEnabled: true
                                                onContainsMouseChanged: {
                                                    tipDelay.done = false;
                                                    if (containsMouse) tipDelay.restart(); else tipDelay.stop();
                                                }
                                                onClicked: root.power(pbtn.modelData.kind)
                                            }
                                        }
                                    }
                                }
                                Row {
                                    anchors { right: root.powerShown ? powerRow.left : parent.right
                                              rightMargin: root.powerShown ? 12 : 10; verticalCenter: parent.verticalCenter
                                              verticalCenterOffset: 3 }
                                    spacing: 14
                                    Repeater {
                                        model: root.footerHints
                                        Row {
                                            id: hintRow
                                            required property var modelData
                                            spacing: 6
                                            // one flat chip per shortcut, slanted like the card and
                                            // the row's action chip (no keycap border or lip)
                                            Item {
                                                id: keyChip
                                                anchors.verticalCenter: parent.verticalCenter
                                                readonly property real k: root.slant
                                                width: keyRow.implicitWidth + 14 + k * height
                                                height: 18
                                                Shape {
                                                    anchors.fill: parent
                                                    preferredRendererType: Shape.CurveRenderer
                                                    ShapePath {
                                                        fillColor: root.tint(root.cFg, 0.10)
                                                        strokeColor: "transparent"
                                                        PathSvg { path: root.paraPath(keyChip.k * keyChip.height, 0, keyChip.width - keyChip.k * keyChip.height,
                                                                                      keyChip.height, keyChip.k, 4) }
                                                    }
                                                }
                                                Row {
                                                    id: keyRow
                                                    anchors.centerIn: parent
                                                    spacing: 1
                                                    Repeater {
                                                        model: root.keyParts(hintRow.modelData[0])
                                                        Text {
                                                            required property var modelData
                                                            anchors.verticalCenter: parent.verticalCenter
                                                            text: modelData[0]
                                                            color: root.tint(root.cFg, 0.85)
                                                            font.family: modelData[1] ? root.glyphFont : root.uiFont
                                                            font.pixelSize: modelData[1] ? 14 : 11
                                                            font.weight: Font.DemiBold
                                                            font.letterSpacing: modelData[1] ? 0 : 0.3
                                                        }
                                                    }
                                                }
                                            }
                                            Text {
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: modelData[1]
                                                color: root.cMuted
                                                font.family: root.uiFont
                                                font.pixelSize: 13
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    ShaderEffectSource {
                        id: snap
                        sourceItem: pane
                        live: false
                        // shown (all but invisibly) while capturing: a hidden source
                        // never renders, so the snapshot would catch the new mode
                        visible: root.doorOpen || doorWait.running
                        x: root.doorOpen ? -root.doorStep * box.width * root.doorT : 0
                        opacity: root.doorOpen ? 1 - 0.55 * root.doorT : 0.01
                    }
                    // Where you are in the Left/Right cycle: ‹ dots › at the footer's
                    // left. It sits on the stage, not the pane, so it stays put while
                    // the doors slide and the active pill glides to the new mode.
                    // Click a dot (or a chevron) to go there.
                    Row {
                        id: modeDots
                        readonly property real cy: col.y + footer.y + footer.height / 2 + 3
                        x: col.x + 8 + box.leanAt(cy)
                        y: cy - height / 2
                        spacing: 5
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u2039"
                            color: prevArea.containsMouse ? root.cFg : root.cMuted
                            font.family: root.uiFont
                            font.pixelSize: 15
                            MouseArea { id: prevArea; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                                        onClicked: root.cycleMode(-1) }
                        }
                        Repeater {
                            model: root.modeCycle.length
                            Rectangle {
                                id: dot
                                required property int index
                                readonly property bool on: index === root.modeIndex
                                anchors.verticalCenter: parent.verticalCenter
                                readonly property bool tick: root.fresh     // fresh: slanted ticks, not dots
                                width: tick ? (on ? 18 : 5) : (on ? 16 : 6)
                                height: tick ? 10 : 6
                                radius: tick ? 1.5 : 3
                                // ticks: sheared to lean like "/", about the dot's centre line
                                transform: Matrix4x4 {
                                    matrix: dot.tick ? Qt.matrix4x4(1, -0.32, 0, 0.32 * dot.height / 2,  0, 1, 0, 0,  0, 0, 1, 0,  0, 0, 0, 1)
                                                     : Qt.matrix4x4()
                                }
                                antialiasing: true
                                color: on ? root.cTint : root.tint(root.cFg, dotArea.containsMouse ? 0.5 : 0.22)
                                Behavior on width {
                                    enabled: root.motion
                                    NumberAnimation { duration: root.mo.spatialDefault.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.spatialDefault.c }
                                }
                                // breathes while Claude answers or the mic listens
                                SequentialAnimation on opacity {
                                    running: dot.on && (root.answering || root.listening) && root.motion
                                    loops: Animation.Infinite
                                    onRunningChanged: if (!running) dot.opacity = 1
                                    NumberAnimation { to: 0.3; duration: 450 }
                                    NumberAnimation { to: 1; duration: 450 }
                                }
                                MouseArea {
                                    id: dotArea
                                    anchors.fill: parent
                                    anchors.margins: -4
                                    hoverEnabled: true
                                    onClicked: if (!dot.on) root.goMode(dot.index, dot.index > root.modeIndex ? 1 : -1)
                                }
                            }
                        }
                        Text {
                            anchors.verticalCenter: parent.verticalCenter
                            text: "\u203A"
                            color: nextArea.containsMouse ? root.cFg : root.cMuted
                            font.family: root.uiFont
                            font.pixelSize: 15
                            MouseArea { id: nextArea; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true
                                        onClicked: root.cycleMode(1) }
                        }
                    }
                    // the incoming door's leading edge: a bright seam on the lean
                    Shape {
                        visible: root.doorOpen
                        anchors.fill: parent
                        opacity: 1 - root.doorT
                        preferredRendererType: Shape.CurveRenderer
                        ShapePath {
                            id: seam
                            readonly property real x0: stage.edge0 + pane.x + (root.doorStep > 0 ? 0 : box.width)
                            strokeWidth: 2
                            strokeColor: Qt.lighter(root.cTint, 1.3)
                            fillColor: "transparent"
                            capStyle: ShapePath.RoundCap
                            startX: x0; startY: 6
                            PathLine { x: seam.x0 - root.slant * (box.height - 6); y: box.height - 6 }
                        }
                    }
                }
            }

            // launch confetti: little stars burst from the launched icon and drift down
            Item {
                id: sparks
                z: 10
                property real t: 1
                property var bits: []
                property color col: "white"
                property string emoji: ""
                function fire(px, py, c, emoji) {
                    sparks.x = px; sparks.y = py; sparks.col = c; sparks.emoji = emoji || "";
                    const b = [], n = sparks.emoji ? 14 : 22;
                    for (let i = 0; i < n; i++)
                        b.push({ a: (i / n) * 2 * Math.PI + Math.random() * 0.5, r: 55 + Math.random() * 85,
                                 star: Math.random() < 0.6, s: 0.7 + Math.random() * 0.8, spin: Math.random() < 0.5 ? -1 : 1,
                                 light: Math.random() < 0.4 });
                    sparks.bits = b;
                    burst.restart();
                }
                NumberAnimation { id: burst; target: sparks; property: "t"; from: 0; to: 1; duration: 650; easing.type: Easing.OutCubic }
                Repeater {
                    model: sparks.bits
                    Text {
                        required property var modelData
                        readonly property real t: sparks.t
                        // an emoji pick throws a handful of that emoji instead of stars
                        text: sparks.emoji || (modelData.star ? "\u2726" : "\u25CF")
                        color: modelData.light ? Qt.lighter(sparks.col, 1.5) : sparks.col
                        font.family: sparks.emoji ? root.emojiFont : "DejaVu Sans"
                        font.pixelSize: (sparks.emoji ? 20 : modelData.star ? 22 : 9) * modelData.s
                        x: Math.cos(modelData.a) * modelData.r * t - width / 2
                        y: Math.sin(modelData.a) * modelData.r * t + 18 * t * t - height / 2
                        opacity: t < 1 ? Math.min(1, (1 - t) * 2.5) : 0
                        scale: 1.3 - 0.7 * t
                        rotation: modelData.spin * 220 * t
                    }
                }
            }

            // A slowly turning gradient border in the mode's color; brighter and
            // faster in Ask Claude and while listening ("thinking").
            Shape {
                id: ring
                readonly property bool active: root.listening || root.mode === "claude"
                anchors.fill: box
                preferredRendererType: Shape.CurveRenderer
                opacity: active ? 1 : 0.7
                Behavior on opacity { NumberAnimation { duration: root.mo.effectSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: root.mo.effectSlow.c } }

                ShapePath {
                    strokeWidth: -1
                    fillRule: ShapePath.OddEvenFill
                    fillGradient: ConicalGradient {
                        id: sweep
                        centerX: ring.width / 2 + box.leanAt(ring.height / 2)
                        centerY: ring.height / 2
                        GradientStop { position: 0.00; color: root.tint(root.cTint, 1) }
                        GradientStop { position: 0.18; color: root.tint(root.cTint, 0) }
                        GradientStop { position: 0.50; color: Qt.lighter(root.cTint, 1.35) }
                        GradientStop { position: 0.68; color: root.tint(root.cTint, 0) }
                        GradientStop { position: 1.00; color: root.tint(root.cTint, 1) }
                        NumberAnimation on angle {
                            from: 0; to: 360; duration: ring.active ? 3200 : 6400
                            loops: Animation.Infinite
                            running: ring.visible && root.shown && root.motion
                        }
                    }
                    // outer edge minus inner edge = a 2px rounded ring
                    PathSvg { path: box.outline(0) + " " + box.outline(2) }
                }
            }
        }

        // Launch: the selected row's highlight is flung off to the right on the
        // card's lean, stretching into a streak brightest at its leading edge,
        // while a parallelogram ripple spreads from the row underneath (in step
        // with the keyboard's rgb-cue ripple). On the window, not the card, so
        // it outlives the card's quick fade.
        Item {
            id: fling
            z: 20
            property real t: 1          // streak: 0 at the row .. 1 gone
            property real rt: 1         // ripple: 0 at the row .. 1 spread out
            property real w: 0
            property real h: 0
            property color col: "white"
            readonly property real k: root.slantRest
            readonly property real travel: 560
            readonly property bool running: flingAnim.running
            visible: running
            function fire(rowItem) {
                const p = rowItem.mapToItem(win.contentItem, 0, 0);
                fling.x = p.x; fling.y = p.y; fling.w = rowItem.width; fling.h = rowItem.height;
                fling.col = root.cMode;
                flingAnim.restart();
            }
            ParallelAnimation {
                id: flingAnim
                NumberAnimation { target: fling; property: "t"; from: 0; to: 1; duration: 320; easing.type: Easing.InCubic }
                NumberAnimation { target: fling; property: "rt"; from: 0; to: 1; duration: 560; easing.type: Easing.OutCubic }
            }
            // the ripple, under the streak
            Shape {
                width: fling.w; height: fling.h
                opacity: 0.85 * (1 - fling.rt)
                preferredRendererType: Shape.CurveRenderer
                ShapePath {
                    fillColor: "transparent"
                    strokeColor: fling.col
                    strokeWidth: 3 - 2 * fling.rt
                    PathSvg {
                        path: root.paraInset(fling.k * fling.h / 2 + 0.5, 0.5, fling.w - fling.k * fling.h - 1, fling.h - 1,
                                             fling.k, 12, -56 * fling.rt)
                    }
                }
            }
            // the streak: its leading edge races ahead, the tail follows slower
            Shape {
                id: streak
                width: fling.w; height: fling.h
                y: -14 * fling.t                       // drifts up a touch, along with the card
                opacity: fling.t < 0.5 ? 1 : (1 - fling.t) / 0.5
                preferredRendererType: Shape.CurveRenderer
                readonly property real lead: fling.w + fling.travel * fling.t
                readonly property real tail: fling.travel * 0.45 * fling.t
                ShapePath {
                    strokeColor: "transparent"
                    fillGradient: LinearGradient {
                        x1: streak.tail; y1: 0; x2: streak.lead; y2: 0
                        GradientStop { position: 0; color: root.tint(fling.col, 0) }
                        GradientStop { position: 0.6; color: root.tint(fling.col, 0.30) }
                        GradientStop { position: 0.94; color: root.tint(Qt.lighter(fling.col, 1.35), 0.85) }
                        GradientStop { position: 1; color: root.tint(Qt.lighter(fling.col, 1.7), 1) }
                    }
                    PathSvg {
                        path: root.paraPath(streak.tail + fling.k * fling.h / 2, 0, streak.lead - streak.tail - fling.k * fling.h,
                                            fling.h, fling.k, 12)
                    }
                }
            }
        }
    }
}
