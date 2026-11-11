// agent-kit launcher: a keyboard-first app launcher in Quickshell, themed from the
// same palette as the dictation HUD (dictation-osd-theme -> kdeglobals).
//
//   (text)      apps, ranked by fuzzy match + how often you open them;
//               plain arithmetic is answered inline (Enter copies it)
//   ? text      ask Claude (opens Claude Code with the prompt, via agent-launch)
//   = expr      qalc: units, conversions, functions ("= 3 ft to cm")
//   > cmd       run a command in kitty
//   lock / sleep / restart / shut down / log out   are searchable too
//   Alt+Z (or the mic)  speak instead of typing (dictation add-on)
//
// Keys: Up/Down (or Ctrl+J/K, Tab) select, Enter runs, Esc closes.
// Toggled by:  qs -p ~/.local/share/agent-kit/launcher ipc call launcher toggle
// Run by agent-launcher.service. Launch counts: ~/.local/state/agent-kit/launcher-history.json

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import Quickshell.Widgets

ShellRoot {
    id: root

    readonly property string rt: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
    readonly property string home: Quickshell.env("HOME")
    readonly property int maxRows: 8

    property bool shown: false
    property string query: ""
    property var results: []
    property int sel: 0
    property var history: ({})      // desktop id -> { n: count, t: last ms }
    property var kdeUsage: ({})     // desktop id -> KDE activity score (decays over time)
    property string calcOut: ""     // qalc / inline arithmetic result
    property var style: ({})

    // ---- palette ------------------------------------------------------------
    function pal(role, fallback) {
        const c = style && style.colors ? style.colors[role] : undefined;
        if (!c) return fallback;
        const m = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$/.exec(c);
        if (m) return Qt.rgba(m[1] / 255, m[2] / 255, m[3] / 255, m[4] === undefined ? 1 : Number(m[4]));
        return c;
    }
    property color cAccent: "#3DAEE9"
    property color cFg: "#FCFCFC"
    property color cMuted: Qt.rgba(0.63, 0.66, 0.69, 0.8)
    onStyleChanged: {
        cAccent = pal("accent", "#3DAEE9");
        cFg = pal("foreground", "#FCFCFC");
        cMuted = pal("muted", Qt.rgba(0.63, 0.66, 0.69, 0.8));
        cRec = pal("error", "#DA4453");
    }
    readonly property color cBase: Qt.rgba(0.07, 0.08, 0.09, 0.94)
    property color cRec: "#DA4453"              // recording red, as on the dictation HUD

    FileView {
        path: root.rt + "/voxtype/quickshell-style.json"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: { try { root.style = JSON.parse(text()); } catch (e) {} }
    }

    FileView {
        id: historyFile
        path: root.home + "/.local/state/agent-kit/launcher-history.json"
        printErrors: false
        onLoaded: { try { root.history = JSON.parse(text()) || {}; } catch (e) { root.history = {}; } }
    }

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
        // debugging/tests: set the query the way typing does
        function type(text: string): void { input.text = text; root.query = text; }
        function state(): string {
            return JSON.stringify({ shown: root.shown, query: root.query, input: input.text,
                                    calc: root.calcOut, results: root.results.map(r => r.title),
                                    voice: { has: root.hasVoice, listening: root.listening, vox: root.voxState, note: root.voiceNote } });
        }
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
        // The same launch history Kickoff's "frequently used" reads; KIO
        // (and so kstart) records every app launch into it.
        command: ["sqlite3", "-readonly", "-separator", "\t",
                  root.home + "/.local/share/kactivitymanagerd/resources/database",
                  "select substr(targettedResource, 14), max(cachedScore) from ResourceScoreCache " +
                  "where targettedResource like 'applications:%' group by 1"]
        stdout: StdioCollector {
            onStreamFinished: {
                const u = {};
                for (const line of this.text.split("\n")) {
                    const [id, sc] = line.split("\t");
                    if (id) u[id.replace(/\.desktop$/, "")] = Number(sc) || 0;
                }
                root.kdeUsage = u;
                if (root.shown) root.refresh();
            }
        }
    }

    function show(text) {
        usage.running = true;
        query = text;
        input.text = text;
        sel = 0;
        refresh();
        shown = true;
    }
    function hide() {
        if (listening) cancelVoice();
        voiceNote = "";
        shown = false;
    }

    // ---- voice (Alt+Z) ------------------------------------------------------
    // Records through the dictation add-on's Voxtype daemon, but writes the
    // transcript to a file instead of typing it, then puts it in the search
    // box (mapped: "ask Claude …" -> "? …", "what's 12 times 3" -> "= 12 * 3",
    // "open firefox" -> "firefox"). Nothing runs until you press Enter. Typing
    // a prefix first ("?", "=", ">") and then speaking keeps that prefix.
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
            if (++tries >= 10) { stop(); root.listening = false; root.note("Nothing heard"); }
        }
    }
    Timer { id: noteTimer; interval: 3000; onTriggered: root.voiceNote = "" }
    function note(t) { voiceNote = t; noteTimer.restart(); }

    Process {
        id: voxStart
        onExited: (code) => {
            if (code !== 0 && root.listening) {
                root.listening = false;
                root.note("Dictation isn't running");
            }
        }
    }

    function voxArgs(cmd) {
        return [voxtype, "record", cmd, "--file=" + voiceFile, "--no-auto-submit", "--no-smart-auto-submit"];
    }

    function toggleVoice() {
        if (!hasVoice) { note("Needs the dictation add-on"); return; }
        if (listening) {
            if (voxState === "recording") Quickshell.execDetached(voxArgs("toggle"));
            return;                          // already transcribing: wait for it
        }
        if (voxState !== "idle") { note("Dictation is busy"); return; }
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
        const q = voicePrefix ? voicePrefix + " " + (voicePrefix === "=" ? spokenMath(t) : t) : voiceQuery(t);
        query = q;
        input.text = q;
        input.cursorPosition = q.length;
    }

    function voiceQuery(t) {
        let m = /^(?:hey|ok|okay|ask)\s+claude\b[,:]?\s*(.+)$/i.exec(t);
        if (m) return "? " + m[1].charAt(0).toUpperCase() + m[1].slice(1);
        const s = t.replace(/[.!?,;:]+$/, "").trim();
        m = /^(?:calculate|compute|what's|whats|what is|convert)\s+(.+)$/i.exec(s);
        if (m) return "= " + spokenMath(m[1]);
        m = /^(?:open|launch|start)\s+(.+)$/i.exec(s);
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
          cmd: ["qdbus6", "org.kde.LogoutPrompt", "/LogoutPrompt", "promptLogout"] }
    ]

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

    // Usage bonus: KDE's decaying launch score (firefox ~290 -> +34,
    // a weekly app ~10 -> +14) plus a little for launches from here.
    function frecency(id) {
        let b = 6 * Math.log(1 + (kdeUsage[id] || 0));
        const h = history[id];
        if (h) {
            const days = (Date.now() - h.t) / 86400000;
            b += Math.min(10, h.n) * (days < 1 ? 1 : days < 7 ? 0.6 : 0.3);
        }
        return b;
    }

    readonly property string mode: query.startsWith("?") ? "claude"
                                   : query.startsWith("=") ? "calc"
                                   : query.startsWith(">") ? "run" : "apps"
    readonly property string arg: mode === "apps" ? query.trim() : query.slice(1).trim()

    function isArithmetic(s) {
        return /^[\d\s.,+\-*\/^%()]+$/.test(s) && /\d/.test(s) && /[+\-*\/^%]/.test(s.replace(/^-/, ""));
    }

    // Deferred: this handler can run before the `mode`/`arg` bindings have
    // seen the new query, which ranked the previous query (and a voice
    // transcript, set in one go, was never ranked at all).
    onQueryChanged: { sel = 0; Qt.callLater(refresh); }

    // The app list is scanned in the background on first use: touch it at
    // startup, and re-rank whenever it fills in or an app is (un)installed.
    Connections {
        target: DesktopEntries.applications
        function onValuesChanged() { if (root.shown) root.refresh(); }
    }
    Component.onCompleted: DesktopEntries.applications.values.length

    function wantsCalc() { return mode === "calc" || (mode === "apps" && isArithmetic(arg)); }

    function refresh() {
        calcOut = "";
        if (wantsCalc()) runQalc();
        if (mode === "claude") {
            results = [{ title: arg ? arg : "Ask Claude…", sub: "Ask Claude · opens Claude Code",
                         glyph: "\u{F06A9}", accent: true,
                         cmd: arg ? [home + "/.local/bin/agent-launch", arg] : null }];
            return;
        }
        if (mode === "run") {
            results = [{ title: arg ? arg : "Run a command…", sub: "Run in kitty",
                         glyph: "\u{F018D}", accent: true,
                         cmd: arg ? ["kitty", "--hold", "sh", "-c", arg] : null }];
            return;
        }
        if (mode === "calc") { results = [calcItem()]; return; }

        const q = arg.toLowerCase();
        const apps = DesktopEntries.applications.values.filter(e => !e.noDisplay);
        let out = [];
        for (const e of apps) {
            let s;
            if (!q) s = frecency(e.id) > 0.5 ? 1 : 0;
            else s = Math.max(score(q, e.name), 0.8 * score(q, e.genericName),
                              0.6 * Math.max(0, ...(e.keywords || []).map(k => score(q, k))),
                              0.5 * score(q, e.id));
            if (s <= 0) continue;
            out.push({ title: e.name, sub: e.genericName || e.comment || "", icon: e.icon,
                       entry: e, match: s, rank: s + frecency(e.id) });
        }
        if (q) for (const it of systemItems) {
            const s = Math.max(score(q, it.title), ...it.words.split(" ").map(w => 0.9 * score(q, w)));
            if (s > 0) out.push(Object.assign({ match: s, rank: s }, it));
        }
        // Once something matches a word start or better, drop the loose
        // (substring / scattered-letter) matches; frecency can't lift them back.
        if (q && out.some(r => r.match >= 55)) out = out.filter(r => r.match >= 40);
        out.sort((a, b) => b.rank - a.rank || a.title.localeCompare(b.title));
        // The window is sized for maxRows rows, calculator row included.
        const calc = isArithmetic(arg);
        out = out.slice(0, calc ? maxRows - 1 : maxRows);
        if (calc) out.unshift(calcItem());
        results = out;
    }

    function calcItem() {
        return { title: calcOut || (arg ? "…" : "Calculate…"), sub: arg ? arg + "  ·  Enter copies" : "qalc",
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

    // ---- run ----------------------------------------------------------------
    function activate(i) {
        const it = results[i];
        if (!it) return;
        if (it.calc) {
            if (!calcOut) return;
            Quickshell.execDetached(["wl-copy", "--", calcOut]);
        } else if (it.entry) {
            // kstart hands the app to KIO, which puts it in its own systemd scope,
            // so restarting this service never takes your apps down with it.
            Quickshell.execDetached(["kstart", "--application", it.entry.id]);
            const h = Object.assign({}, history);
            h[it.entry.id] = { n: ((h[it.entry.id] || {}).n || 0) + 1, t: Date.now() };
            history = h;
            historyFile.setText(JSON.stringify(h));
        } else if (it.cmd) {
            Quickshell.execDetached(it.cmd);
        } else {
            return;
        }
        hide();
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
        visible: true
        color: "transparent"
        anchors { top: true; bottom: true; left: true; right: true }
        exclusionMode: ExclusionMode.Ignore
        mask: Region { item: root.shown ? outside : null }
        WlrLayershell.layer: root.shown || card.opacity > 0 ? WlrLayer.Overlay : WlrLayer.Background
        WlrLayershell.namespace: "agent-launcher"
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
            x: Math.round((win.width - width) / 2)
            y: Math.round(win.height * 0.2) + (root.shown ? 0 : -12)
            opacity: root.shown ? 1 : 0
            scale: root.shown ? 1 : 0.97
            Behavior on opacity { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            Behavior on scale { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }
            Behavior on y { NumberAnimation { duration: 160; easing.type: Easing.OutCubic } }

            // soft shadow + accent glow
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    anchors.fill: box
                    anchors.margins: -(index + 1) * 3
                    radius: box.radius + (index + 1) * 3
                    color: "transparent"
                    border.width: 3
                    border.color: Qt.rgba(root.cAccent.r, root.cAccent.g, root.cAccent.b, 0.10 - index * 0.022)
                }
            }

            Rectangle {
                id: box
                width: parent.width
                height: col.height + 20
                radius: 18
                color: root.cBase
                border.width: 1
                border.color: Qt.rgba(root.cAccent.r, root.cAccent.g, root.cAccent.b, 0.45)

                // swallow clicks on the card's padding so they don't reach `outside`
                MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }

                Column {
                    id: col
                    x: 10; y: 10
                    width: parent.width - 20
                    spacing: 6

                    // search row
                    Item {
                        width: parent.width
                        height: 58
                        Text {
                            id: glyph
                            anchors.verticalCenter: parent.verticalCenter
                            x: 14
                            text: root.mode === "claude" ? "\u{F06A9}" : root.mode === "calc" ? "\u{F00EC}"
                                  : root.mode === "run" ? "\u{F018D}" : "\u{F0349}"
                            color: root.cAccent
                            font.family: "MesloLGL Nerd Font Propo"
                            font.pixelSize: 24
                        }
                        TextInput {
                            id: input
                            anchors { left: glyph.right; leftMargin: 14; right: chip.left; rightMargin: 8
                                      verticalCenter: parent.verticalCenter }
                            text: root.query
                            onTextEdited: root.query = text
                            color: root.cFg
                            selectionColor: root.cAccent
                            font.pixelSize: 24
                            focus: true
                            clip: true
                            Connections {
                                target: root
                                function onShownChanged() {
                                    if (root.shown) { input.text = root.query; input.forceActiveFocus(); input.cursorPosition = input.text.length; }
                                }
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                visible: !input.text
                                text: root.listening
                                      ? (root.voxState === "recording" ? "Listening…   Alt+Z to stop, Esc to cancel" : "Transcribing…")
                                      : "Search apps  ·  ? ask Claude  ·  = calc  ·  > run" + (root.hasVoice ? "  ·  Alt+Z speak" : "")
                                color: root.cMuted
                                font.pixelSize: 20
                            }
                            Keys.onPressed: (ev) => {
                                const n = root.results.length;
                                const ctrl = ev.modifiers & Qt.ControlModifier;
                                if (ev.key === Qt.Key_Escape) { root.listening ? root.cancelVoice() : root.hide(); }
                                else if (ev.key === Qt.Key_Z && (ev.modifiers & Qt.AltModifier)) { root.toggleVoice(); }
                                else if (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) { root.activate(root.sel); }
                                else if (ev.key === Qt.Key_Down || ev.key === Qt.Key_Tab || (ctrl && (ev.key === Qt.Key_J || ev.key === Qt.Key_N))) {
                                    if (n) root.sel = (root.sel + 1) % n;
                                } else if (ev.key === Qt.Key_Up || ev.key === Qt.Key_Backtab || (ctrl && (ev.key === Qt.Key_K || ev.key === Qt.Key_P))) {
                                    if (n) root.sel = (root.sel - 1 + n) % n;
                                } else return;
                                ev.accepted = true;
                            }
                        }
                        Rectangle {
                            id: chip
                            readonly property bool voice: root.listening || !!root.voiceNote
                            anchors { right: mic.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            visible: voice || root.mode !== "apps"
                            width: visible ? chipText.implicitWidth + 22 : 0
                            height: 28
                            radius: 14
                            color: chip.voice ? Qt.rgba(root.cRec.r, root.cRec.g, root.cRec.b, 0.22)
                                              : Qt.rgba(root.cAccent.r, root.cAccent.g, root.cAccent.b, 0.22)
                            Text {
                                id: chipText
                                anchors.centerIn: parent
                                text: root.listening ? (root.voxState === "recording" ? "Listening" : "Transcribing")
                                      : root.voiceNote ? root.voiceNote
                                      : ({ claude: "Ask Claude", calc: "Calculator", run: "Run" })[root.mode] || ""
                                color: chip.voice ? root.cRec : root.cAccent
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
                            color: root.listening ? Qt.rgba(root.cRec.r, root.cRec.g, root.cRec.b, 0.25)
                                   : micArea.containsMouse ? Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.08) : "transparent"
                            Text {
                                id: micGlyph
                                anchors.centerIn: parent
                                text: root.listening && root.voxState !== "recording" ? "\u{F051F}" : "\u{F036C}"
                                color: root.listening ? root.cRec : root.cMuted
                                font.family: "MesloLGL Nerd Font Propo"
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
                        width: parent.width; height: 1
                        visible: list.count > 0
                        color: Qt.rgba(root.cFg.r, root.cFg.g, root.cFg.b, 0.08)
                    }

                    ListView {
                        id: list
                        width: parent.width
                        height: count * 56
                        interactive: false
                        model: root.results
                        currentIndex: root.sel
                        highlightMoveDuration: 110
                        highlight: Rectangle {
                            radius: 12
                            color: Qt.rgba(root.cAccent.r, root.cAccent.g, root.cAccent.b, 0.18)
                            Rectangle {
                                width: 3; height: 24; radius: 2
                                x: 4; anchors.verticalCenter: parent.verticalCenter
                                color: root.cAccent
                            }
                        }
                        Behavior on height { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }

                        delegate: Item {
                            id: row
                            required property var modelData
                            required property int index
                            width: list.width
                            height: 56

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onEntered: root.sel = row.index
                                onClicked: root.activate(row.index)
                            }
                            Item {
                                id: iconBox
                                x: 16; width: 34; height: 34
                                anchors.verticalCenter: parent.verticalCenter
                                IconImage {
                                    anchors.fill: parent
                                    visible: !!row.modelData.icon
                                    source: row.modelData.icon ? Quickshell.iconPath(row.modelData.icon, "application-x-executable") : ""
                                    // Not asynchronous: theme icons loaded on the pixmap reader
                                    // thread come back as the generic fallback (and log "Cannot
                                    // create children for a parent that is in a different thread").
                                    // Eight cached 34px icons load fast enough on the GUI thread.
                                }
                                Text {
                                    anchors.centerIn: parent
                                    visible: !row.modelData.icon
                                    text: row.modelData.glyph || ""
                                    color: row.modelData.accent ? root.cAccent : root.cFg
                                    font.family: "MesloLGL Nerd Font Propo"
                                    font.pixelSize: 24
                                }
                            }
                            Column {
                                anchors { left: iconBox.right; leftMargin: 14; right: parent.right; rightMargin: 16
                                          verticalCenter: parent.verticalCenter }
                                spacing: 1
                                Text {
                                    width: parent.width
                                    text: row.modelData.title
                                    color: root.cFg
                                    font.pixelSize: 17
                                    font.weight: row.index === root.sel ? Font.DemiBold : Font.Normal
                                    elide: Text.ElideRight
                                }
                                Text {
                                    width: parent.width
                                    visible: !!row.modelData.sub
                                    text: row.modelData.sub || ""
                                    color: root.cMuted
                                    font.pixelSize: 13
                                    elide: Text.ElideRight
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
