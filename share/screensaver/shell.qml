// agent-kit screensaver (Quickshell): slow aurora ribbons on black for an
// OLED screen, with a dim clock that drifts so nothing burns in.
//
// Shows after IDLE_SECONDS without input, unless something asked to keep the
// screen on: Wayland idle inhibitors (video players, fullscreen browsers) via
// IdleMonitor.respectInhibitors, and Plasma's power-management inhibitions
// (games and players using org.freedesktop.ScreenSaver) via PowerDevil's
// HasInhibition(4 = screen settings). Not over the lock screen.
// Any key, click or mouse movement dismisses it; that input is swallowed.
//
// Plasma's own timings are meant to be: no dimming, screen off + lock at
// 10 min, sleep at 15 (the screensaver covers 3..10 min).
//
// Testing: qs -p ~/.local/share/agent-kit/screensaver ipc call screensaver start|stop|state  (not "show": qs reads that as its own `ipc show`)
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

ShellRoot {
    id: root

    readonly property int idleSeconds: Number(Quickshell.env("AGENT_SCREENSAVER_IDLE") || 180)
    readonly property string home: Quickshell.env("HOME")

    // idle long enough and nothing objects
    property bool allowed: false
    property bool forced: false             // ipc start (testing)
    readonly property bool active: forced || (idle.isIdle && allowed)
    // windows exist while active or fading out
    property real fade: 0
    readonly property bool drawn: active || fade > 0

    onActiveChanged: {
        if (active) {
            fadeOut.stop();
            fadeIn.restart();
        } else {
            fadeIn.stop();
            fadeOut.restart();
        }
    }
    NumberAnimation { id: fadeIn; target: root; property: "fade"; to: 1; duration: 3000; easing.type: Easing.InOutSine }
    NumberAnimation { id: fadeOut; target: root; property: "fade"; to: 0; duration: 220; easing.type: Easing.OutCubic }

    IdleMonitor {
        id: idle
        timeout: root.idleSeconds
        respectInhibitors: true
        onIsIdleChanged: {
            if (isIdle) {
                check.running = true;
            } else {
                root.allowed = false;
                root.forced = false;
            }
        }
    }

    // Plasma inhibitions and the lock screen: prints "ok" only if neither is on.
    Process {
        id: check
        command: ["sh", "-c",
            "[ \"$(qdbus6 org.kde.Solid.PowerManagement.PolicyAgent /org/kde/Solid/PowerManagement/PolicyAgent " +
            "org.kde.Solid.PowerManagement.PolicyAgent.HasInhibition 4 2>/dev/null)\" = false ] && " +
            "[ \"$(qdbus6 org.freedesktop.ScreenSaver /ScreenSaver org.freedesktop.ScreenSaver.GetActive 2>/dev/null)\" != true ] && echo ok"]
        stdout: StdioCollector {
            onStreamFinished: root.allowed = idle.isIdle && text.trim() === "ok"
        }
    }

    // ---- palette: by time of day, the daytime one in the Plasma accent ----------
    property color accent: "#3DAEE9"
    FileView {
        path: root.home + "/.config/kdeglobals"
        watchChanges: true
        printErrors: false
        onFileChanged: reload()
        onLoaded: {
            const m = /^AccentColor=(\d+),(\d+),(\d+)/m.exec(text());
            if (m) root.accent = Qt.rgba(m[1] / 255, m[2] / 255, m[3] / 255, 1);
        }
    }
    property int hour: new Date().getHours()
    Timer { interval: 60000; running: true; repeat: true; onTriggered: root.hour = new Date().getHours() }
    readonly property var palette: hour >= 21 || hour < 5
        ? { a: "#5a3ad0", b: "#13a89a", c: "#8a3ab0", level: 0.6 }     // night: deep indigo, teal; dim
        : hour < 8
        ? { a: "#e06a80", b: "#e8a850", c: "#7a4ab0", level: 0.8 }      // dawn: rose, amber
        : hour < 17
        ? { a: root.accent, b: "#2fc3a8", c: "#4a7fe8", level: 0.9 }    // day: your accent
        : { a: "#c03a90", b: "#e87840", c: "#5a3ac0", level: 0.8 }      // dusk: magenta, orange

    IpcHandler {
        target: "screensaver"
        function start(): void { root.allowed = true; root.forced = true; }
        function stop(): void { root.forced = false; root.allowed = false; }
        function state(): string {
            return JSON.stringify({ idle: idle.isIdle, allowed: root.allowed, forced: root.forced,
                                    active: root.active, fade: root.fade, hour: root.hour,
                                    idleSeconds: root.idleSeconds });
        }
    }

    // One window per screen, created fresh each time it shows (a layer surface
    // isn't recreated when the TV's output comes back after sleep).
    Variants {
        model: root.drawn ? Quickshell.screens : []
        PanelWindow {
            id: win
            required property var modelData
            screen: modelData
            color: "black"
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "agent-screensaver"
            // keys go here, not to the window underneath
            WlrLayershell.keyboardFocus: root.active ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Item {
                id: scene
                anchors.fill: parent
                opacity: root.fade
                focus: true
                Keys.onPressed: event => { event.accepted = true; root.forced = false; }

                // time in seconds, advanced 24 times a second (the ribbons are slow;
                // more frames would only cost power)
                property real t: (Date.now() / 1000) % 100000
                Timer {
                    interval: 42; running: root.drawn; repeat: true
                    onTriggered: scene.t = (Date.now() / 1000) % 100000
                }

                // the aurora, drawn at a third of the resolution and scaled up
                Item {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.smooth: true
                    layer.textureSize: Qt.size(Math.round(width / 3), Math.round(height / 3))
                    ShaderEffect {
                        anchors.fill: parent
                        property real time: scene.t
                        property real aspect: width / Math.max(1, height)
                        property real level: root.palette.level
                        property color colA: root.palette.a
                        property color colB: root.palette.b
                        property color colC: root.palette.c
                        Behavior on colA { ColorAnimation { duration: 30000 } }
                        Behavior on colB { ColorAnimation { duration: 30000 } }
                        Behavior on colC { ColorAnimation { duration: 30000 } }
                        Behavior on level { NumberAnimation { duration: 30000 } }
                        fragmentShader: Qt.resolvedUrl("aurora.frag.qsb")
                    }
                }

                // dim clock, wandering slowly over the whole screen
                Column {
                    id: clock
                    spacing: 4
                    opacity: 0.32
                    readonly property real tx: scene.t / 431
                    readonly property real ty: scene.t / 577 + 1.3
                    x: (win.width - width) * (0.5 + 0.42 * Math.sin(tx))
                    y: (win.height - height) * (0.5 + 0.40 * Math.sin(ty))
                    property date now: new Date()
                    Timer { interval: 1000; running: root.drawn; repeat: true; onTriggered: clock.now = new Date() }
                    // 12-hour time with a small AM/PM beside it ("AP" in the
                    // format is what makes Qt use the 12-hour clock)
                    Row {
                        anchors.horizontalCenter: parent.horizontalCenter
                        spacing: 10
                        readonly property string full: Qt.formatTime(clock.now, "h:mm AP")
                        Text {
                            id: hm
                            text: parent.full.replace(/\s*[AP]M$/i, "")
                            color: "white"
                            font.family: "Inter"
                            font.weight: Font.Light
                            font.pixelSize: 96
                        }
                        Text {
                            anchors.baseline: hm.baseline
                            text: parent.full.slice(-2)
                            color: "white"
                            font.family: "Inter"
                            font.pixelSize: 28
                            font.letterSpacing: 1.5
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Qt.formatDate(clock.now, "dddd d MMMM")
                        color: "white"
                        font.family: "Inter"
                        font.pixelSize: 22
                        font.letterSpacing: 1.5
                    }
                }

                // swallow clicks and hide the pointer
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.BlankCursor
                    onPressed: root.forced = false
                    onPositionChanged: if (root.forced && root.fade >= 1) root.forced = false
                }
            }
        }
    }
}
