import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick

// cpu / ram / temperature / disk as a quiet block on the desktop, top left below the bar.
// Measured by stats.sh every few seconds; clicks pass through to whatever is underneath.
PanelWindow {
    id: root
    property string cpu: "-"
    property string ram: "-"
    property string temp: "-"
    property string disk: "-"

    anchors { top: true; left: true }
    margins { top: Theme.barHeight + Theme.m; left: Theme.l }
    implicitWidth: col.implicitWidth
    implicitHeight: col.implicitHeight
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Background
    WlrLayershell.namespace: "desktop-stats"
    mask: Region {}

    Process {
        id: stats
        command: ["sh", Quickshell.shellPath("stats.sh")]
        stdout: StdioCollector {
            onStreamFinished: {
                const p = text.trim().split(" ")
                if (p.length === 4) { root.cpu = p[0]; root.ram = p[1]; root.temp = p[2]; root.disk = p[3] }
            }
        }
    }
    Timer {
        interval: 3000; running: true; repeat: true; triggeredOnStart: true
        onTriggered: stats.running = true
    }

    Column {
        id: col
        spacing: Theme.s
        Repeater {
            model: [
                { kind: "cpu", label: "CPU", value: root.cpu + "%", hot: false },
                { kind: "ram", label: "RAM", value: root.ram + "%", hot: false },
                { kind: "temp", label: "TEMP", value: root.temp + "°", hot: Number(root.temp) >= 85 },
                { kind: "disk", label: "DISK", value: root.disk + "%", hot: false }
            ]
            delegate: Row {
                required property var modelData
                spacing: Theme.s
                StatIcon { kind: modelData.kind; color: modelData.hot ? Theme.bright : Theme.dim; anchors.verticalCenter: parent.verticalCenter }
                Text {
                    width: 44
                    text: modelData.label
                    color: Theme.dim
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    text: modelData.value
                    color: modelData.hot ? Theme.bright : Theme.text
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }
        }
    }
}
