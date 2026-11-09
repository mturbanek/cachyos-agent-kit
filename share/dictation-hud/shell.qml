// agent-kit dictation HUD: a click-through Quickshell overlay drawn around
// Voxtype's own orb (which it never touches), so Voxtype upgrades can't break it.
//
//   above the orb   which mode you're in: Dictate / Clean up / Ask Claude / Reminder
//   bezel           elapsed time against max_duration_secs (amber 30 s before the
//                   cut-off, red for the last 10 s); a spinner while working
//   below the orb   the timer, "Claude is tidying…", then a short result
//                   ("Cleaned up", "Nothing heard", "Reminder · Fri 9:00 AM")
//
// Inputs, all files:
//   $XDG_RUNTIME_DIR/voxtype/state                  idle/recording/transcribing
//   $XDG_RUNTIME_DIR/voxtype/profile_override       the profile this recording uses
//   $XDG_RUNTIME_DIR/voxtype/quickshell-style.json  orb position and colors
//   $XDG_RUNTIME_DIR/agent-kit/dictation-status.json  from `dictation-status`
//   ~/.config/voxtype/config.toml                   max_duration_secs
//
// Run by dictation-hud.service:  qs -p ~/.local/share/agent-kit/dictation-hud

import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: hud

    readonly property string rt: Quickshell.env("XDG_RUNTIME_DIR") || "/run/user/1000"
    readonly property string home: Quickshell.env("HOME")

    // ---- inputs -------------------------------------------------------------
    property string vtState: "idle"
    property string prevState: "idle"
    property string profileRaw: ""
    property var style: ({})
    property int maxSecs: 180

    // ---- session ------------------------------------------------------------
    property double sessionStart: 0      // ms epoch when recording began
    property double recordStart: 0
    property double now: Date.now()
    property string mode: "dictate"
    property string stageText: ""
    property double lastSeq: 0
    property bool statusPrimed: false    // ignore whatever was there at startup

    // ---- result flash -------------------------------------------------------
    property string flashText: ""
    property string flashKind: "ok"
    property bool flashing: false

    readonly property bool active: vtState === "recording" || vtState === "transcribing"
                                   || vtState === "streaming"
    readonly property real elapsed: vtState === "recording" && recordStart > 0
                                    ? Math.max(0, (now - recordStart) / 1000) : 0
    readonly property real remaining: maxSecs - elapsed

    readonly property var modes: ({
        "dictate": { glyph: "\u{F036C}", label: "Dictate" },
        "clean":   { glyph: "\u{F00E2}", label: "Clean up" },
        "agent":   { glyph: "\u{F06A9}", label: "Ask Claude" },
        "remind":  { glyph: "\u{F0020}", label: "Reminder" }
    })
    readonly property var modeInfo: modes[mode] || { glyph: "\u{F036C}", label: mode }

    // ---- colors (Voxtype writes CSS rgba() strings) -------------------------
    function col(role, fallback) {
        const c = style && style.colors ? style.colors[role] : undefined;
        if (!c) return fallback;
        const m = /^rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)\s*(?:,\s*([\d.]+)\s*)?\)$/.exec(c);
        if (m) return Qt.rgba(m[1] / 255, m[2] / 255, m[3] / 255, m[4] === undefined ? 1 : Number(m[4]));
        return c;
    }
    readonly property color cAccent: col("accent", "#3DAEE9")
    readonly property color cFg: col("foreground", "#FCFCFC")
    readonly property color cSurface: col("surface", Qt.rgba(0.12, 0.13, 0.15, 0.86))
    readonly property color cMuted: col("muted", Qt.rgba(0.63, 0.66, 0.69, 0.8))
    readonly property color cWarn: col("warning", "#F67400")
    readonly property color cError: col("error", "#DA4453")
    readonly property color cOk: col("success", "#27AE60")
    readonly property color cWorking: col("transcribing", "#F67400")

    function fmt(secs) {
        const s = Math.max(0, Math.floor(secs));
        return Math.floor(s / 60) + ":" + String(s % 60).padStart(2, "0");
    }

    // ---- state machine ------------------------------------------------------
    onVtStateChanged: {
        const prev = prevState;
        prevState = vtState;
        if (vtState === "recording" && prev !== "recording") {
            if (prev === "idle" || sessionStart === 0) {
                sessionStart = Date.now();
                mode = "dictate";
                // Forget the last session's profile: if this one uses the same
                // profile, the reload below wouldn't change profileRaw, so
                // onProfileRawChanged wouldn't fire and the badge would stay
                // on "Dictate".
                profileRaw = "";
                stageText = "";
            }
            recordStart = Date.now();
            flashing = false;
            profileView.reload();
        } else if (vtState === "idle" && prev === "recording") {
            // Straight from recording to idle without a transcription: either a
            // cancel (which posts its own result) or Voxtype dropped it.
            nothingHeard.restart();
        } else if (vtState === "idle") {
            stageText = "";
        }
        statusView.reload();
    }

    onProfileRawChanged: {
        if (active && profileRaw.length > 0) mode = profileRaw;
    }

    function takeStatus(txt) {
        let o;
        try { o = JSON.parse(txt); } catch (e) { return; }
        if (!o || !o.seq || o.seq <= lastSeq) return;
        lastSeq = o.seq;
        if (!statusPrimed) { statusPrimed = true; return; }
        if (o.seq < sessionStart - 1000) return;          // left over from before
        if (o.stage === "result") {
            nothingHeard.stop();
            stageText = "";
            flash(o.kind || "ok", o.text || "");
        } else if (active) {
            stageText = o.text || "";
        }
    }

    function flash(kind, text) {
        flashKind = kind;
        flashText = text;
        flashing = true;
        flashTimer.interval = kind === "error" ? 4500 : kind === "warn" ? 3500 : 2400;
        flashTimer.restart();
    }

    Timer {
        id: nothingHeard
        interval: 450
        onTriggered: if (hud.vtState === "idle") hud.flash("warn", "Nothing heard")
    }
    Timer {
        id: flashTimer
        onTriggered: hud.flashing = false
    }
    // Clock for the timer, and a cheap poll for files that are created and
    // deleted (inotify on a missing path doesn't fire).
    Timer {
        interval: 200
        repeat: true
        running: hud.active || hud.flashing || nothingHeard.running
        onTriggered: {
            hud.now = Date.now();
            if (hud.active) profileView.reload();
            statusView.reload();
        }
    }

    FileView {
        path: hud.rt + "/voxtype/state"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const s = (text() || "idle").trim();
            if (s !== hud.vtState) {
                if (hud.vtState === "idle" && s !== "idle" && hud.sessionStart === 0)
                    hud.sessionStart = Date.now();
                hud.vtState = s;
            }
        }
        onLoadFailed: hud.vtState = "idle"
    }
    FileView {
        id: profileView
        path: hud.rt + "/voxtype/profile_override"
        printErrors: false
        onLoaded: hud.profileRaw = (text() || "").trim()
        onLoadFailed: hud.profileRaw = ""
    }
    FileView {
        id: statusView
        path: hud.rt + "/agent-kit/dictation-status.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: hud.takeStatus(text())
        onLoadFailed: hud.statusPrimed = true
    }
    FileView {
        path: hud.rt + "/voxtype/quickshell-style.json"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { hud.style = JSON.parse(text()); } catch (e) {} }
    }
    FileView {
        path: hud.home + "/.config/voxtype/config.toml"
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const m = /^\s*max_duration_secs\s*=\s*(\d+)/m.exec(text());
            hud.maxSecs = m ? Number(m[1]) : 60;
        }
    }

    // ---- surface ------------------------------------------------------------
    PanelWindow {
        id: win
        visible: hud.active || hud.flashing || caption.opacity > 0.01
        anchors { top: true; bottom: true; left: true; right: true }
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "agent-kit-dictation-hud"
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        // Click-through: no input region at all.
        mask: Region { intersection: Intersection.Subtract; width: win.width; height: win.height }

        // Same geometry as Voxtype's OsdSurface, from the same style file.
        readonly property string layout: hud.style.layout || "orb"
        readonly property bool round: layout === "orb"
        readonly property int cardW: layout === "orb" ? 168 : layout === "tile" ? 176
                                   : layout === "minimal" ? 260 : layout === "wide" ? 560 : 400
        readonly property int cardH: layout === "orb" ? 168 : layout === "tile" ? 176
                                   : layout === "minimal" ? 48 : 48
        readonly property int margin: hud.style.margin_px !== undefined ? hud.style.margin_px : 24
        readonly property string pos: hud.style.position || "bottom-center"
        readonly property real cardX: pos.indexOf("left") >= 0 ? margin
            : pos.indexOf("right") >= 0 ? Math.max(margin, width - cardW - margin)
            : Math.max(margin, (width - cardW) / 2)
        readonly property real cardY: (pos === "top-left" || pos === "top-right") ? margin
            : (pos === "bottom-left" || pos === "bottom-right") ? Math.max(margin, height - cardH - margin)
            : Math.max(margin, Math.min(height - cardH - margin,
                  height * (hud.style.top_margin !== undefined ? hud.style.top_margin : 0.85)))
        readonly property real cx: cardX + cardW / 2
        readonly property real gap: round ? 30 : 10

        // Bezel: time used against the limit, or a spinner while working.
        Canvas {
            id: bezel
            visible: win.round && hud.active
            readonly property real r: win.cardW / 2 + 4
            width: 2 * r + 8; height: width
            x: win.cx - width / 2
            y: win.cardY + win.cardH / 2 - height / 2
            property real spin: 0
            readonly property bool working: hud.vtState !== "recording"
            readonly property real frac: Math.min(1, hud.elapsed / Math.max(1, hud.maxSecs))
            readonly property color tone: working ? (hud.stageText ? hud.cAccent : hud.cWorking)
                : hud.remaining <= 10 ? hud.cError : hud.remaining <= 30 ? hud.cWarn : hud.cAccent
            NumberAnimation on spin {
                running: bezel.visible && bezel.working
                from: 0; to: 2 * Math.PI; duration: 1100; loops: Animation.Infinite
            }
            onSpinChanged: requestPaint()
            onFracChanged: requestPaint()
            onToneChanged: requestPaint()
            onWorkingChanged: requestPaint()
            onPaint: {
                const ctx = getContext("2d");
                ctx.reset();
                const c = width / 2;
                ctx.lineWidth = 3;
                ctx.lineCap = "round";
                ctx.strokeStyle = Qt.rgba(hud.cFg.r, hud.cFg.g, hud.cFg.b, 0.10);
                ctx.beginPath(); ctx.arc(c, c, r, 0, 2 * Math.PI); ctx.stroke();
                ctx.strokeStyle = tone;
                ctx.beginPath();
                if (working) {
                    ctx.arc(c, c, r, spin - Math.PI / 2, spin - Math.PI / 2 + Math.PI * 0.45);
                } else if (frac > 0.002) {
                    ctx.arc(c, c, r, -Math.PI / 2, -Math.PI / 2 + frac * 2 * Math.PI);
                }
                ctx.stroke();
            }
        }

        // Mode badge above the orb.
        Pill {
            id: badge
            shown: hud.active
            glyph: hud.modeInfo.glyph
            label: hud.modeInfo.label
            tint: hud.cAccent
            x: win.cx - width / 2
            y: win.cardY - win.gap - height
        }

        // Timer, working step, or result below the orb.
        Pill {
            id: caption
            readonly property bool lastSecs: hud.vtState === "recording" && hud.remaining <= 30
            shown: hud.active || hud.flashing
            glyph: hud.flashing ? (hud.flashKind === "ok" ? "\u{F012C}"
                                 : hud.flashKind === "error" ? "\u{F0156}"
                                 : hud.flashKind === "muted" ? "\u{F073A}" : "\u{F0026}")
                 : hud.vtState === "recording" ? "" : "\u{F051F}"
            label: hud.flashing ? hud.flashText
                 : hud.vtState === "recording"
                    ? (lastSecs ? hud.fmt(hud.remaining) + " left" : hud.fmt(hud.elapsed))
                    : (hud.stageText || "Transcribing…")
            tint: hud.flashing ? (hud.flashKind === "ok" ? hud.cOk
                                : hud.flashKind === "error" ? hud.cError
                                : hud.flashKind === "muted" ? hud.cMuted : hud.cWarn)
                : lastSecs ? (hud.remaining <= 10 ? hud.cError : hud.cWarn)
                : hud.vtState === "recording" ? hud.cFg : (hud.stageText ? hud.cAccent : hud.cWorking)
            mono: hud.vtState === "recording" && !hud.flashing
            x: win.cx - width / 2
            y: Math.min(win.height - height - 8, win.cardY + win.cardH + win.gap)
        }
    }

    component Pill: Rectangle {
        id: pill
        property bool shown: false
        property string glyph: ""
        property string label: ""
        property color tint: "white"
        property bool mono: false
        opacity: shown ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
        height: 34
        width: row.implicitWidth + 28
        radius: height / 2
        color: hud.cSurface
        border.width: 1
        border.color: Qt.rgba(tint.r, tint.g, tint.b, 0.45)
        Behavior on width { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
        Row {
            id: row
            anchors.centerIn: parent
            spacing: 8
            Text {
                visible: pill.glyph.length > 0
                anchors.verticalCenter: parent.verticalCenter
                text: pill.glyph
                font.family: "MesloLGL Nerd Font Propo"
                font.pixelSize: 17
                color: pill.tint
            }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: pill.label
                font.pixelSize: 15
                font.family: pill.mono ? "Noto Sans Mono" : ""
                font.weight: Font.DemiBold
                color: pill.mono ? pill.tint : hud.cFg
            }
        }
    }
}
