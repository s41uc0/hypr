import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Widgets
import Quickshell.Services.Pipewire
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
        color: Theme.bg

        property string cpu: "-"
        property string ram: "-"
        property string temp: "-"
        property string disk: "-"
        property var sink: Pipewire.defaultAudioSink
        readonly property int focusedId: Hyprland.focusedWorkspace ? Hyprland.focusedWorkspace.id : -1
        readonly property int highestWs: {
            let m = 0
            for (const w of Hyprland.workspaces.values) if (w.id > m) m = w.id
            return m
        }

        // cpu / ram / temperature / disk, measured by stats.sh every few seconds
        Process {
            id: stats
            command: ["sh", Quickshell.shellPath("stats.sh")]
            stdout: StdioCollector {
                onStreamFinished: {
                    const p = text.trim().split(" ")
                    if (p.length === 4) { bar.cpu = p[0]; bar.ram = p[1]; bar.temp = p[2]; bar.disk = p[3] }
                }
            }
        }
        Timer {
            interval: 3000; running: true; repeat: true; triggeredOnStart: true
            onTriggered: stats.running = true
        }

        PwObjectTracker { objects: [bar.sink] }

        SystemClock { id: clock; precision: SystemClock.Minutes }

        // middle: date and time
        Text {
            anchors.centerIn: parent
            text: Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
            color: Theme.bright
            font.family: Theme.font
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
                    Layout.preferredWidth: 32
                    Layout.fillHeight: true

                    Text {
                        anchors.centerIn: parent
                        text: ws.wsId
                        color: ws.active ? Theme.bright : Theme.dim
                        font.family: Theme.font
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

        // right: stats, volume, tray (network and other applets live in the tray)
        RowLayout {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 6 }
            spacing: 0

            Stat { text: "CPU " + bar.cpu + "%" }
            Stat { text: "RAM " + bar.ram + "%" }
            Stat { text: "TEMP " + bar.temp + "°C"; color: Number(bar.temp) >= 85 ? Theme.bright : Theme.text }
            Stat { text: "DISK " + bar.disk + "%" }
            Stat {
                text: !bar.sink || !bar.sink.audio ? "VOL -" : bar.sink.audio.muted ? "VOL muted" : "VOL " + Math.round(bar.sink.audio.volume * 100) + "%"
                color: bar.sink && bar.sink.audio && bar.sink.audio.muted ? Theme.dim : Theme.text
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
        }
    }
}
