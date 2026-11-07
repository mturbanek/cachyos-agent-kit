import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.plasma.plasma5support as P5Support
import org.kde.kirigami as Kirigami

PlasmoidItem {
    id: root

    readonly property string usageCmd: '"$HOME"/.local/bin/claude-usage'
    readonly property string launchCmd: '"$HOME"/.local/bin/agent-launch'

    property var usage: ({})
    property date now: new Date()

    readonly property var session: usage.session || {}
    readonly property var weekly: usage.weekly || {}
    readonly property bool hasData: session.percent !== undefined && session.percent !== null

    function countdown(iso) {
        const ms = new Date(iso) - now
        if (!(ms > 0)) return i18n("now")
        const m = Math.round(ms / 60000)
        const d = Math.floor(m / 1440), h = Math.floor(m % 1440 / 60), mm = m % 60
        return d ? `${d}d ${h}h` : h ? `${h}h ${mm}m` : `${mm}m`
    }

    function when(iso) {
        return Qt.formatDateTime(new Date(iso), "ddd h:mm AP")
    }

    function levelColor(pct) {
        return pct >= 90 ? Kirigami.Theme.negativeTextColor
             : pct >= 75 ? Kirigami.Theme.neutralTextColor
             : Kirigami.Theme.textColor
    }

    function refresh(force) {
        usageSource.connectSource(usageCmd + (force ? " --force" : ""))
    }

    P5Support.DataSource {
        id: usageSource
        engine: "executable"
        onNewData: (source, data) => {
            disconnectSource(source)
            try {
                root.usage = JSON.parse(data.stdout)
            } catch (e) {
                root.usage = Object.assign({}, root.usage, { error: data.stderr || i18n("claude-usage failed") })
            }
        }
    }

    P5Support.DataSource {
        id: launcher
        engine: "executable"
        onNewData: (source) => disconnectSource(source)
    }

    Timer {
        interval: 5 * 60 * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh(false)
    }

    Timer {
        interval: 30 * 1000
        running: true
        repeat: true
        onTriggered: root.now = new Date()
    }

    Plasmoid.icon: "speedometer"
    Plasmoid.contextualActions: [
        PlasmaCore.Action {
            text: i18n("Open Claude Code")
            icon.name: "utilities-terminal"
            onTriggered: launcher.connectSource(root.launchCmd)
        },
        PlasmaCore.Action {
            text: i18n("Refresh")
            icon.name: "view-refresh"
            onTriggered: root.refresh(true)
        }
    ]

    toolTipMainText: i18n("Claude usage")
    toolTipSubText: hasData
        ? i18n("Session %1% · resets in %2\nWeek %3% · resets %4",
               session.percent, countdown(session.resets_at),
               weekly.percent, when(weekly.resets_at))
          + (usage.error ? "\n" + usage.error : "")
        : (usage.error || i18n("Loading…"))

    // In a vertical panel the width is fixed by the panel thickness, so stack
    // the icon above the label and claim height instead of width.
    readonly property bool vertical: Plasmoid.formFactor === PlasmaCore.Types.Vertical

    compactRepresentation: MouseArea {
        Layout.minimumWidth: root.vertical ? -1 : grid.implicitWidth
        Layout.preferredWidth: root.vertical ? -1 : grid.implicitWidth
        Layout.minimumHeight: root.vertical ? grid.implicitHeight : -1
        Layout.preferredHeight: root.vertical ? grid.implicitHeight : -1
        onClicked: root.expanded = !root.expanded

        GridLayout {
            id: grid
            anchors.centerIn: parent
            width: root.vertical ? parent.width : implicitWidth
            flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
            rows: root.vertical ? 2 : 1
            columns: root.vertical ? 1 : 2
            rowSpacing: 0
            columnSpacing: Kirigami.Units.smallSpacing

            Kirigami.Icon {
                source: "speedometer"
                Layout.alignment: Qt.AlignCenter
                Layout.preferredWidth: Kirigami.Units.iconSizes.small
                Layout.preferredHeight: Kirigami.Units.iconSizes.small
                color: root.levelColor(Math.max(root.session.percent || 0, root.weekly.percent || 0))
                isMask: true
            }
            PlasmaComponents.Label {
                Layout.alignment: Qt.AlignCenter
                Layout.fillWidth: root.vertical
                Layout.maximumWidth: root.vertical ? grid.width : -1
                horizontalAlignment: Text.AlignHCenter
                // Shrink "100%" to fit a thin vertical panel instead of overflowing it
                fontSizeMode: root.vertical ? Text.HorizontalFit : Text.FixedSize
                minimumPixelSize: 6
                text: root.hasData ? `${root.session.percent}%` : "–"
                color: root.levelColor(root.session.percent || 0)
                opacity: root.usage.error ? 0.6 : 1
            }
        }
    }

    fullRepresentation: ColumnLayout {
        Layout.preferredWidth: Kirigami.Units.gridUnit * 18
        spacing: Kirigami.Units.largeSpacing

        PlasmaExtras.Heading {
            level: 4
            text: root.usage.plan ? i18n("Claude %1", root.usage.plan.charAt(0).toUpperCase() + root.usage.plan.slice(1))
                                  : i18n("Claude usage")
        }

        Repeater {
            model: [
                { label: i18n("Session (5 hours)"), w: root.session, rel: true },
                { label: i18n("Week"), w: root.weekly, rel: false },
            ]
            delegate: ColumnLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: Kirigami.Units.smallSpacing

                RowLayout {
                    PlasmaComponents.Label { text: modelData.label; Layout.fillWidth: true }
                    PlasmaComponents.Label {
                        text: root.hasData ? `${modelData.w.percent}%` : "–"
                        color: root.levelColor(modelData.w.percent || 0)
                        font.bold: true
                    }
                }
                PlasmaComponents.ProgressBar {
                    Layout.fillWidth: true
                    from: 0; to: 100
                    value: modelData.w.percent || 0
                }
                PlasmaComponents.Label {
                    visible: !!modelData.w.resets_at
                    text: modelData.rel ? i18n("Resets in %1", root.countdown(modelData.w.resets_at))
                                        : i18n("Resets %1 (in %2)", root.when(modelData.w.resets_at),
                                               root.countdown(modelData.w.resets_at))
                    opacity: 0.7
                    font: Kirigami.Theme.smallFont
                }
            }
        }

        PlasmaComponents.Label {
            visible: (root.usage.breakdown || []).length > 0
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            opacity: 0.7
            font: Kirigami.Theme.smallFont
            text: i18n("This week: %1",
                       (root.usage.breakdown || []).map(r => `${r.name} ${r.percent}%`).join(" · "))
        }

        PlasmaComponents.Label {
            visible: !!root.usage.error
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            color: Kirigami.Theme.negativeTextColor
            text: root.usage.error || ""
        }

        RowLayout {
            PlasmaComponents.Label {
                Layout.fillWidth: true
                opacity: 0.6
                font: Kirigami.Theme.smallFont
                text: root.usage.fetched_at
                    ? i18n("Updated %1", Qt.formatDateTime(new Date(root.usage.fetched_at * 1000), "h:mm AP"))
                    : ""
            }
            PlasmaComponents.ToolButton {
                icon.name: "view-refresh"
                onClicked: root.refresh(true)
                PlasmaComponents.ToolTip { text: i18n("Refresh") }
            }
            PlasmaComponents.Button {
                text: i18n("Open Claude Code")
                icon.name: "utilities-terminal"
                onClicked: {
                    launcher.connectSource(root.launchCmd)
                    root.expanded = false
                }
            }
        }
    }
}
