import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts

Variants {
    model: Quickshell.screens

    PanelWindow {
        id: bar
        required property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: Theme.barHeight
        color: submap === "resize" ? "#bf616a" : Theme.bg

        property string submap: ""
        Connections {
            target: Hyprland
            function onRawEvent(e) {
                if (e.name === "submap") bar.submap = e.data
                else if (/window|workspace/.test(e.name)) clients.running = true
            }
        }

        // workspace id -> { addr, name } of the first window opened there (kept until it closes or moves away)
        property var firstApp: ({})
        Process {
            id: clients
            command: ["hyprctl", "clients", "-j"]
            running: true
            stdout: StdioCollector {
                onStreamFinished: {
                    let list = []
                    try { list = JSON.parse(text) } catch (e) { return }
                    const old = bar.firstApp, next = {}
                    for (const c of list) {
                        if (!c.mapped || c.workspace.id < 1) continue
                        const id = c.workspace.id
                        const keep = old[id] && list.some(w => w.address === old[id].addr && w.workspace.id === id)
                        if (keep) next[id] = old[id]
                        else if (!next[id]) next[id] = { addr: c.address, name: c.class }
                    }
                    bar.firstApp = next
                }
            }
        }

        property var sink: Pipewire.defaultAudioSink
        readonly property int focusedId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
        readonly property int highestWs: {
            let m = 0
            for (const w of Hyprland.workspaces.values) if (w.id > m) m = w.id
            return m
        }

        PwObjectTracker { objects: [bar.sink] }

        SystemClock { id: clock; precision: SystemClock.Minutes }

        // middle: date and time
        Text {
            anchors.centerIn: parent
            text: bar.submap === "resize" ? "RESIZE" : Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
            color: Theme.bright
            font.family: Theme.barFont
            font.pixelSize: Theme.fontSize
        }

        // left: workspaces (at least 5, more when you use them)
        RowLayout {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: 6 }
            spacing: 0
            Repeater {
                model: Math.max(5, bar.highestWs)
                delegate: Item {
                    id: ws
                    required property int index
                    readonly property int wsId: index + 1
                    readonly property bool active: bar.focusedId === wsId
                    // the icon of the first app opened here (from its desktop entry), the number when empty
                    readonly property var app: bar.firstApp[wsId]
                    readonly property var entry: app ? DesktopEntries.heuristicLookup(app.name) : null
                    Layout.preferredWidth: app ? 36 : 32
                    Layout.fillHeight: true

                    IconImage {
                        visible: ws.app !== undefined
                        anchors.centerIn: parent
                        implicitSize: 18
                        opacity: ws.active ? 1 : 0.55
                        source: Quickshell.iconPath(ws.entry ? ws.entry.icon : (ws.app ? ws.app.name.toLowerCase() : ""), "application-x-executable")
                    }
                    Text {
                        id: label
                        visible: ws.app === undefined
                        anchors.centerIn: parent
                        text: ws.wsId
                        color: ws.active ? Theme.bright : Theme.dim
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize
                    }
                    Rectangle {
                        visible: ws.active
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 2
                        color: Theme.accent
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Quickshell.execDetached(["hyprctl", "dispatch", "hl.dsp.focus({ workspace = " + ws.wsId + " })"])
                    }
                }
            }
        }

        // right, left to right: notifications, tray (network and other applets live there), volume, battery;
        // the stats are on the desktop (DesktopStats.qml)
        RowLayout {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 6 }
            spacing: 0

            Stat {
                text: "" + (Notifs.count > 0 ? " " + Notifs.count : "")
                color: Notifs.count > 0 ? Theme.bright : Theme.dim
                MouseArea {
                    anchors.fill: parent
                    onClicked: Notifs.centreOpen = !Notifs.centreOpen
                }
            }

            Repeater {
                model: SystemTray.items
                delegate: MouseArea {
                    id: tray
                    required property var modelData
                    Layout.preferredWidth: 30
                    Layout.fillHeight: true
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.LeftButton) modelData.activate()
                        else if (modelData.hasMenu) {
                            const p = mapToItem(null, 0, height)
                            modelData.display(bar, p.x, p.y)
                        }
                    }
                    IconImage {
                        anchors.centerIn: parent
                        implicitSize: 16
                        source: tray.modelData.icon
                    }
                }
            }

            Item {
                readonly property bool muted: !bar.sink || !bar.sink.audio || bar.sink.audio.muted
                implicitWidth: volRow.width + 8
                Layout.fillHeight: true
                Row {
                    id: volRow
                    spacing: 3
                    anchors.centerIn: parent
                    StatIcon { kind: "volume"; muted: parent.parent.muted; level: bar.sink && bar.sink.audio ? bar.sink.audio.volume : 0; color: parent.parent.muted ? Theme.dim : Theme.text; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: bar.sink && bar.sink.audio && !bar.sink.audio.muted ? Math.round(bar.sink.audio.volume * 100) + "%" : ""
                        visible: text !== ""
                        color: Theme.text
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: if (bar.sink && bar.sink.audio) bar.sink.audio.muted = !bar.sink.audio.muted
                    onWheel: w => {
                        if (!bar.sink || !bar.sink.audio) return
                        const v = bar.sink.audio.volume + (w.angleDelta.y > 0 ? 0.05 : -0.05)
                        bar.sink.audio.volume = Math.max(0, Math.min(2, v))
                    }
                }
            }

            Row {
                id: batRow
                readonly property var bat: UPower.displayDevice
                visible: bat && bat.isPresent
                spacing: 3
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Layout.alignment: Qt.AlignVCenter
                StatIcon {
                    kind: "battery"
                    level: batRow.bat ? batRow.bat.percentage : 0
                    charging: batRow.bat ? batRow.bat.state === UPowerDeviceState.Charging : false
                    color: charging ? "#a3be8c" : batRow.bat && batRow.bat.percentage < 0.15 ? Theme.bright : Theme.text
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: batRow.bat ? Math.round(batRow.bat.percentage * 100) + "%" : ""
                    color: batRow.bat && batRow.bat.state === UPowerDeviceState.Charging ? "#a3be8c" : Theme.text
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
}
