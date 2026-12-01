/*
 Slant: an Alt+Tab window switcher in the agent-kit launcher's style.

 No panel: a row of floating glass tiles, one per window, each cut to the
 launcher's lean, with its thumbnail inside and a soft shadow under it. The
 selected window sits in the middle, full size, rimmed and glowing in the
 Plasma accent, its edge lit from above like the launcher's card (2.23.0);
 its neighbours shrink and fade toward the ends, and the row
 slides as the selection moves, leaning into the motion. The title sits on a
 small slanted chip under the selected tile, so text never lands on a busy
 wallpaper. Opening, the tiles fall in from above the top of the screen,
 the selected one first and then its neighbours outward, while the lean
 straightens (as the launcher's does); then a shine sweeps across the
 selected tile.

 Runs inside KWin: keep to QtQuick, Shapes and Effects (no QtMultimedia).
 */
import QtQuick
import QtQuick.Shapes
import QtQuick.Effects
import org.kde.plasma.core as PlasmaCore
import org.kde.kwin as KWin
import org.kde.kirigami as Kirigami

KWin.TabBoxSwitcher {
    id: tabBox

    // ---- look: shared with the launcher (share/launcher/shell.qml) ----------
    // The Plasma accent, as the launcher's Apps mode uses: the scheme's focus
    // color is the accent itself (highlightColor is the darker selection shade).
    readonly property color cTint: Kirigami.Theme.focusColor
    readonly property color cFg: Kirigami.Theme.textColor
    readonly property color cMuted: Qt.rgba(0.63, 0.66, 0.69, 0.75)
    readonly property color cBase: Qt.rgba(0.07, 0.08, 0.10, 0.88)
    readonly property real slantRest: 0.1
    function tint(c, a) { return Qt.rgba(c.r, c.g, c.b, a); }
    // motion tokens: the launcher's table (shell.qml `mo`), the ones used here;
    // a duration (ms) and a cubic Bézier, always set together
    readonly property var mo: {
        const t = (ms, c) => ({ d: ms, c: c.concat([1, 1]) });
        return {
            spatialSlow:   t(420, [0.34, 1.60, 0.60, 1.00]),
            smoothDefault: t(200, [0.05, 0.7, 0.1, 1.0]),
            effectFast:    t(120, [0.31, 0.94, 0.34, 1.00])
        };
    }
    readonly property string uiFont: {
        const have = Qt.fontFamilies();
        for (const f of ["Inter Variable", "Inter", "Geist", "Fira Sans"])
            if (have.indexOf(f) >= 0) return f;
        return Kirigami.Theme.defaultFont.family;
    }

    // SVG path of a parallelogram leaning like "/": top edge from (xl, t), w
    // wide, h tall, the bottom edge shifted left by k*h, corners rounded by r.
    function paraPath(xl, t, w, h, k, r) {
        const d = k * h;
        const P = [[xl, t], [xl + w, t], [xl + w - d, t + h], [xl - d, t + h]];
        r = Math.max(0, Math.min(r, h / 2, w / 2));
        const toward = (a, b) => {
            const dx = b[0] - a[0], dy = b[1] - a[1], len = Math.hypot(dx, dy) || 1;
            return [a[0] + dx / len * r, a[1] + dy / len * r];
        };
        let s = "";
        for (let i = 0; i < 4; i++) {
            const cur = P[i], a = toward(cur, P[(i + 3) % 4]), b = toward(cur, P[(i + 1) % 4]);
            s += (i ? " L " : "M ") + a[0] + " " + a[1] + " Q " + cur[0] + " " + cur[1] + " " + b[0] + " " + b[1];
        }
        return s + " Z";
    }
    // the same parallelogram moved in by dd on every side (negative: out)
    function paraInset(xl, t, w, h, k, r, dd) {
        const s = Math.sqrt(1 + k * k);
        return paraPath(xl - k * dd + dd * s, t + dd, w - 2 * dd * s, h - 2 * dd, k, r - dd);
    }

    Instantiator {
        active: tabBox.visible
        delegate: PlasmaCore.Dialog {
            id: dialog
            location: PlasmaCore.Types.Floating
            visible: true
            backgroundHints: PlasmaCore.Dialog.NoBackground
            type: PlasmaCore.Dialog.OnScreenDisplay
            flags: Qt.ToolTip | Qt.X11BypassWindowManagerHint
            x: tabBox.screenGeometry.x + Math.round((tabBox.screenGeometry.width - main.width) / 2)
            // full screen height (transparent): tiles fall in from above the screen
            y: tabBox.screenGeometry.y

            mainItem: FocusScope {
                id: main
                focus: true

                // ---- geometry ------------------------------------------------
                readonly property real aspect: tabBox.screenGeometry.width / Math.max(1, tabBox.screenGeometry.height)
                readonly property int thumbW: 420
                readonly property int thumbH: Math.round(thumbW / aspect)
                readonly property int gap: 30
                readonly property int cellW: thumbW + gap
                readonly property int chipGap: 18      // tile bottom to caption chip
                readonly property int chipH: 40
                readonly property int count: list.count
                // three windows in full with the next ones fading in at the
                // ends. Two or three windows get the same three cells (the
                // selection stays in the middle, so with two one side is empty);
                // one gets one.
                readonly property bool fits: count <= 3
                readonly property int listW: Math.min(tabBox.screenGeometry.width * 0.6,
                                                      count <= 1 ? cellW : fits ? cellW * 3 : cellW * 3.35)
                // room for the lean, shadows, glow and the tiles' entrance
                readonly property int margin: 48
                width: listW + thumbH * 0.3 + margin * 2
                height: tabBox.screenGeometry.height
                // from above the screen's top edge down to a tile's place in the row
                readonly property real fallDist: row.y + thumbH + margin + 40

                // ---- entrance: tiles drop in along the lean, which straightens ----
                property real slant: 0.26
                property real shineT: -1       // -1 idle, 0..1 sweeping across the selected tile
                // Lean into the motion: while the row slides, the tiles lean harder
                // the way they travel (their tops lag, as if carried by the base) and
                // spring back upright, overshooting a little, when it stops.
                // kick is added to the tiles' slant; set from the row's speed.
                property real kick: 0
                Behavior on kick { SpringAnimation { spring: 4.5; damping: 0.22; epsilon: 0.0005 } }
                property real lastX: 0
                property double lastT: 0
                Timer {
                    id: settle          // no scrolling for a moment: let the spring stand them up
                    interval: 50
                    onTriggered: main.kick = 0
                }
                // the entrance is staggered: the selected tile arrives first, then its
                // neighbours follow on both sides, 70 ms per step; each falls from
                // above the top of the screen
                property bool entering: true
                Component.onCompleted: enter.start()
                SequentialAnimation {
                    id: enter
                    ParallelAnimation {
                        NumberAnimation { target: row; property: "opacity"; from: 0; to: 1
                                          duration: tabBox.mo.effectFast.d; easing.type: Easing.BezierSpline; easing.bezierCurve: tabBox.mo.effectFast.c }
                        PauseAnimation { duration: 480 }     // the selected tile has landed
                        NumberAnimation { target: main; property: "slant"; from: 0.26; to: tabBox.slantRest
                                          duration: tabBox.mo.spatialSlow.d; easing.type: Easing.BezierSpline; easing.bezierCurve: tabBox.mo.spatialSlow.c }
                    }
                    ScriptAction { script: { main.entering = false; main.lastX = list.contentX; } }
                    NumberAnimation { target: main; property: "shineT"; from: 0; to: 1; duration: 700; easing.type: Easing.InOutSine }
                    ScriptAction { script: main.shineT = -1 }
                }

                Item {
                    id: row
                    width: main.listW
                    height: main.thumbH + main.chipGap + main.chipH
                    x: main.margin + main.thumbH * 0.15
                    // the row sits where it would if the window were just its own size
                    y: Math.round((main.height - height) / 2)
                    opacity: 0
                    transformOrigin: Item.Top

                    // ---- the carousel ------------------------------------------
                    ListView {
                        id: list
                        width: main.listW
                        height: main.thumbH
                        orientation: ListView.Horizontal
                        model: tabBox.model
                        currentIndex: tabBox.currentIndex
                        interactive: false
                        clip: false
                        highlightRangeMode: ListView.StrictlyEnforceRange
                        preferredHighlightBegin: (width - main.cellW) / 2
                        preferredHighlightEnd: (width + main.cellW) / 2
                        highlightMoveDuration: 260
                        cacheBuffer: main.cellW * 4
                        onCurrentIndexChanged: if (tabBox.currentIndex !== currentIndex) tabBox.currentIndex = currentIndex
                        // row speed -> lean (contentX rising = tiles moving left = tops lag right)
                        onContentXChanged: {
                            const now = Date.now();
                            if (main.entering || main.lastT === 0) {
                                main.lastX = contentX; main.lastT = now;
                                return;
                            }
                            const dt = Math.max(8, now - main.lastT);
                            const v = (contentX - main.lastX) / dt;          // px per ms
                            main.kick = Math.max(-0.2, Math.min(0.2, v * 0.06));
                            main.lastX = contentX; main.lastT = now;
                            settle.restart();
                        }

                        delegate: Item {
                            id: cell
                            required property int index
                            required property var model
                            readonly property bool current: ListView.isCurrentItem
                            width: main.cellW
                            height: main.thumbH
                            // 0 at the middle of the row, 1 one cell away, ...
                            readonly property real dist: Math.abs(x - list.contentX + width / 2 - list.width / 2) / main.cellW
                            z: 10 - dist
                            scale: 1 - Math.min(dist, 2.5) * 0.15
                            // dims with distance, and is gone before its (scaled)
                            // edge passes the end of the row
                            readonly property real reach: dist * main.cellW + main.cellW * scale / 2
                            readonly property real edgeFade: Math.max(0, Math.min(1,
                                    (list.width / 2 + main.gap - reach) / (main.cellW * 0.45)))
                            // only a row longer than the view fades at its ends: with
                            // everything in view the neighbours were drawn at ~30%
                            opacity: main.fits ? 1 : edgeFade
                            // staggered entrance: 0 waiting .. 1 in place, in order of
                            // distance from the selection
                            // (not bound to main.entering: a tile still waiting its turn
                            // when the entrance flag clears would snap into place)
                            property real arrive: 0
                            // each tile falls tilted its own way and straightens as it lands
                            // (the landing overshoot tips it a hair past level, then back)
                            property real tilt: 0
                            Component.onCompleted: {
                                if (!main.entering) { arrive = 1; return; }
                                // not in lockstep: each tile starts a little early or late
                                // and falls at its own speed; the selected one stays quick
                                const d = Math.abs(index - list.currentIndex);
                                wait.duration = 70 * Math.min(3, d) + (d ? Math.random() * 60 : 0);
                                fall.duration = 340 * (d ? 0.75 + Math.random() * 0.55 : 0.8 + Math.random() * 0.2);
                                tilt = (Math.random() < 0.5 ? -1 : 1) * (4 + Math.random() * 6);
                                arriveIn.start();
                            }
                            SequentialAnimation {
                                id: arriveIn
                                PauseAnimation { id: wait; duration: 0 }
                                // falls, speeding up, lands a touch low and settles back
                                NumberAnimation { id: fall; target: cell; property: "arrive"; to: 1.025; duration: 340; easing.type: Easing.InQuad }
                                NumberAnimation { target: cell; property: "arrive"; to: 1; duration: 140; easing.type: Easing.OutQuad }
                            }
                            // neighbours darken rather than turn see-through, so the
                            // wallpaper doesn't wash them out
                            readonly property real dim: Math.min(0.6, Math.max(0, dist - 0.3) * 0.55)

                            Item {
                                id: tile
                                readonly property real k: main.slant + main.kick
                                // arriving: drops in along the lean from up and to the right
                                x: main.gap / 2
                                // (the cell's scale shrinks this offset too: divide it back out,
                                // or smaller neighbours would wait peeking in at the top)
                                y: -(1 - cell.arrive) * main.fallDist / cell.scale
                                rotation: cell.tilt * (1 - cell.arrive) * 1.2
                                width: main.thumbW
                                height: main.thumbH
                                // fits the tile: top edge from k*h to the right side,
                                // bottom edge from 0; its middle stays at width/2
                                function shape(dd, r) {
                                    return tabBox.paraInset(k * height, 0, width - k * height, height, k,
                                                            r === undefined ? 16 : r, dd);
                                }

                                // soft drop shadow (as the launcher's card): blurred, a little
                                // low, on a layer reaching `pad` past the tile on every side so
                                // the blur isn't cut off in a straight line
                                Shape {
                                    id: tileShadow
                                    readonly property real pad: 60
                                    x: -pad; y: -pad + 14
                                    width: tile.width + 2 * pad; height: tile.height + 2 * pad
                                    preferredRendererType: Shape.CurveRenderer
                                    layer.enabled: true
                                    layer.effect: MultiEffect { blurEnabled: true; blur: 1.0; blurMax: 40; autoPaddingEnabled: true }
                                    ShapePath {
                                        fillColor: Qt.rgba(0, 0, 0, 0.55)
                                        strokeColor: "transparent"
                                        PathSvg {
                                            path: tabBox.paraInset(tileShadow.pad + tile.k * tile.height, tileShadow.pad,
                                                                   tile.width - tile.k * tile.height, tile.height, tile.k, 16, 10)
                                        }
                                    }
                                }
                                // accent glow around the selected tile: wide and soft
                                Repeater {
                                    model: cell.current ? 7 : 0
                                    Shape {
                                        required property int index
                                        anchors.fill: parent
                                        preferredRendererType: Shape.CurveRenderer
                                        ShapePath {
                                            fillColor: "transparent"
                                            strokeWidth: 4
                                            strokeColor: tabBox.tint(tabBox.cTint, 0.26 - index * 0.034)   // stronger than the launcher's: it marks the selection
                                            PathSvg { path: tile.shape(-((index + 1) * 4 - 2)) }
                                        }
                                    }
                                }
                                // the tile's glass, behind the thumbnail (see-through
                                // windows sit on it instead of on the wallpaper)
                                Shape {
                                    anchors.fill: parent
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        fillColor: tabBox.cBase
                                        strokeColor: "transparent"
                                        PathSvg { path: tile.shape(0) }
                                    }
                                }
                                // thumbnail, cut to the lean a few px inside the glass
                                Item {
                                    anchors.fill: parent
                                    layer.enabled: true
                                    layer.effect: MultiEffect {
                                        maskEnabled: true
                                        maskSource: thumbMask
                                        maskThresholdMin: 0.5
                                        maskSpreadAtMin: 1.0
                                    }
                                    KWin.WindowThumbnail {
                                        anchors.fill: parent
                                        anchors.margins: 5
                                        wId: cell.model.windowId
                                        opacity: cell.model.minimized ? 0.45 : 1
                                    }
                                    Rectangle {
                                        anchors.fill: parent
                                        color: "black"
                                        opacity: cell.dim
                                    }
                                    // the shine, on the selected tile after the entrance
                                    Rectangle {
                                        visible: cell.current && main.shineT >= 0
                                        width: 140
                                        height: parent.height * 1.6
                                        y: -parent.height * 0.3
                                        x: -200 + (parent.width + 340) * Math.max(0, main.shineT)
                                        rotation: Math.atan(main.slant) * 180 / Math.PI
                                        gradient: Gradient {
                                            orientation: Gradient.Horizontal
                                            GradientStop { position: 0; color: "transparent" }
                                            GradientStop { position: 0.45; color: tabBox.tint(tabBox.cFg, 0.08) }
                                            GradientStop { position: 0.5; color: tabBox.tint(tabBox.cFg, 0.16) }
                                            GradientStop { position: 0.55; color: tabBox.tint(tabBox.cFg, 0.08) }
                                            GradientStop { position: 1; color: "transparent" }
                                        }
                                    }
                                }
                                Shape {
                                    id: thumbMask
                                    anchors.fill: parent
                                    visible: false
                                    layer.enabled: true
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        fillColor: "white"
                                        strokeColor: "transparent"
                                        PathSvg { path: tile.shape(4, 12) }
                                    }
                                }
                                // the edge, lit from above as the launcher's card: bright and
                                // tinted along the top, fading down the sides. The selected tile
                                // gets a 2 px ring in the accent, the others a faint 1 px one.
                                Shape {
                                    anchors.fill: parent
                                    preferredRendererType: Shape.CurveRenderer
                                    ShapePath {
                                        strokeColor: "transparent"
                                        fillRule: ShapePath.OddEvenFill
                                        fillGradient: LinearGradient {
                                            x1: 0; y1: 0; x2: 0; y2: tile.height
                                            GradientStop { position: 0; color: cell.current
                                                ? Qt.tint(tabBox.tint(tabBox.cFg, 0.85), tabBox.tint(tabBox.cTint, 0.55))
                                                : Qt.tint(tabBox.tint(tabBox.cFg, 0.34), tabBox.tint(tabBox.cTint, 0.15)) }
                                            GradientStop { position: 0.4; color: cell.current ? tabBox.tint(tabBox.cTint, 0.95)
                                                                                                : tabBox.tint(tabBox.cFg, 0.10) }
                                            GradientStop { position: 1; color: cell.current ? tabBox.tint(tabBox.cTint, 0.80)
                                                                                              : tabBox.tint(tabBox.cFg, 0.05) }
                                        }
                                        PathSvg { path: tile.shape(0) + " " + tile.shape(cell.current ? 2.5 : 1) }
                                    }
                                }
                                // app icon badge on the lower left
                                Kirigami.Icon {
                                    width: 44; height: 44
                                    x: 14
                                    y: parent.height - height - 12
                                    source: cell.model.icon
                                    opacity: cell.current ? 1 : 0.85
                                }
                            }

                            MouseArea {
                                anchors.fill: parent
                                onClicked: tabBox.model.activate(cell.index)
                            }
                        }
                    }

                    // ---- caption chip: icon + title of the selected window --------
                    Item {
                        id: chip
                        readonly property var cur: list.currentItem ? list.currentItem.model : null
                        // on the lean: below the tiles' middle, so shifted left
                        readonly property real lean: -main.slant * (main.thumbH / 2 + main.chipGap + main.chipH / 2)
                        width: Math.min(captionRow.implicitWidth + 44, main.listW - 40)
                        height: main.chipH
                        x: (row.width - width) / 2 + lean
                        y: main.thumbH + main.chipGap
                        // arrives with the selected tile
                        opacity: list.currentItem ? Math.max(0, Math.min(1, (list.currentItem.arrive - 0.85) * 6.7)) : 1
                        Behavior on width {
                            NumberAnimation { duration: tabBox.mo.smoothDefault.d; easing.type: Easing.BezierSpline
                                              easing.bezierCurve: tabBox.mo.smoothDefault.c }
                        }
                        // the launcher's glass: base, a wash of the accent from the top,
                        // and an edge lit from above
                        Shape {
                            anchors.fill: parent
                            preferredRendererType: Shape.CurveRenderer
                            function at(dd) {
                                return tabBox.paraInset(main.slant * chip.height, 0, chip.width - main.slant * chip.height,
                                                        chip.height, main.slant, 10, dd);
                            }
                            id: chipGlass
                            ShapePath {
                                fillColor: tabBox.cBase
                                strokeColor: "transparent"
                                PathSvg { path: chipGlass.at(0) }
                            }
                            ShapePath {
                                strokeColor: "transparent"
                                fillGradient: LinearGradient {
                                    x1: 0; y1: 0; x2: 0; y2: chip.height
                                    GradientStop { position: 0; color: tabBox.tint(tabBox.cTint, 0.22) }
                                    GradientStop { position: 1; color: "transparent" }
                                }
                                PathSvg { path: chipGlass.at(1) }
                            }
                            ShapePath {
                                strokeColor: "transparent"
                                fillRule: ShapePath.OddEvenFill
                                fillGradient: LinearGradient {
                                    x1: 0; y1: 0; x2: 0; y2: chip.height
                                    GradientStop { position: 0; color: Qt.tint(tabBox.tint(tabBox.cFg, 0.55), tabBox.tint(tabBox.cTint, 0.35)) }
                                    GradientStop { position: 1; color: tabBox.tint(tabBox.cTint, 0.18) }
                                }
                                PathSvg { path: chipGlass.at(0) + " " + chipGlass.at(1) }
                            }
                        }
                        Row {
                            id: captionRow
                            anchors.centerIn: parent
                            spacing: 10
                            Kirigami.Icon {
                                width: 22; height: 22
                                anchors.verticalCenter: parent.verticalCenter
                                source: chip.cur ? chip.cur.icon : ""
                            }
                            Text {
                                anchors.verticalCenter: parent.verticalCenter
                                width: Math.min(implicitWidth, main.listW - 130)
                                text: chip.cur ? chip.cur.caption : ""
                                color: tabBox.cFg
                                font.family: tabBox.uiFont
                                font.pixelSize: 16
                                font.weight: Font.Medium
                                elide: Text.ElideMiddle
                                textFormat: Text.PlainText
                            }
                        }
                    }

                    Text {
                        anchors.centerIn: parent
                        visible: main.count === 0
                        text: "No open windows"
                        color: tabBox.cFg
                        style: Text.Outline
                        styleColor: Qt.rgba(0, 0, 0, 0.6)
                        font.family: tabBox.uiFont
                        font.pixelSize: 17
                    }
                }

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Left) list.decrementCurrentIndex();
                    else if (event.key === Qt.Key_Right) list.incrementCurrentIndex();
                    else return;
                    tabBox.currentIndex = list.currentIndex;
                    event.accepted = true;
                }
            }

            onSceneGraphError: () => {
                // left blank on purpose: QtQuick may otherwise qFatal() on a graphics reset
            }
        }
    }
}
