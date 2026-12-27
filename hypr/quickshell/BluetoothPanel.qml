import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Bluetooth panel under the bar (click the bluetooth icon): power switch, paired and discovered devices.
// Scans while it is open.
Scope {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property bool on: adapter !== null && adapter.enabled
    readonly property var all: adapter ? adapter.devices.values : []
    readonly property var paired: all.filter(d => d.paired || d.bonded)
                                     .sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
    readonly property var found: all.filter(d => !d.paired && !d.bonded && d.name !== ""
                                             && d.name.replace(/-/g, ":").toUpperCase() !== d.address.toUpperCase())   // nameless ones
                                    .sort((a, b) => a.name.localeCompare(b.name))

    function scan(on) { if (adapter && adapter.enabled) adapter.discovering = on }
    function detail(d) {
        if (d.pairing) return "pairing…"
        if (d.state === BluetoothDeviceState.Connecting) return "connecting…"
        if (d.connected) return d.batteryAvailable ? Math.round(d.battery * 100) + "%" : "connected"
        return ""
    }

    IpcHandler {
        target: "bluetooth"
        function toggle(): void { BluetoothState.panelOpen = !BluetoothState.panelOpen }
    }

    Connections {
        target: root.adapter
        // powering on while the panel is open starts a scan
        function onEnabledChanged() { if (BluetoothState.panelOpen) root.scan(true) }
    }

    Panel {
        id: win
        anchorName: "bt"
        open: BluetoothState.panelOpen
        onDismissed: BluetoothState.panelOpen = false
        onVisibleChanged: root.scan(visible)
        implicitWidth: 340
        implicitHeight: Math.min(520, col.implicitHeight + 2 * padding)

        Flickable {
            anchors.fill: parent
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: 2

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    StatIcon { kind: "bluetooth"; level: 1; color: Theme.accent }
                    PanelLabel { text: "Bluetooth"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                    PanelButton {
                        visible: root.on
                        text: root.adapter && root.adapter.discovering ? "scanning…" : "scan"
                        lit: root.adapter !== null && root.adapter.discovering
                        onClicked: {
                            // restart: stop, then start again
                            root.adapter.discovering = false
                            restart.restart()
                        }
                    }
                    PanelButton {
                        visible: root.adapter !== null
                        implicitWidth: 40
                        text: root.on ? "on" : "off"
                        lit: root.on
                        onClicked: root.adapter.enabled = !root.adapter.enabled
                    }
                }
                Timer { id: restart; interval: 300; onTriggered: root.scan(true) }

                PanelLabel {
                    visible: root.adapter === null
                    text: "no bluetooth adapter"
                    color: Theme.dim
                }

                PanelRow { visible: root.on; heading: true; text: "Paired"; Layout.topMargin: 6 }
                // ScriptModel keeps the rows (and the keyboard focus) when the list is sorted again
                Repeater {
                    model: ScriptModel { values: root.on ? root.paired : [] }
                    delegate: PanelRow {
                        required property var modelData
                        text: modelData.name
                        lit: modelData.connected
                        detail: root.detail(modelData)
                        action: "forget"
                        confirm: true
                        onClicked: modelData.connected ? modelData.disconnect() : modelData.connect()
                        onSecondary: modelData.forget()
                    }
                }
                PanelLabel {
                    visible: root.on && root.paired.length === 0
                    text: "no paired devices"
                    color: Theme.dim
                    Layout.leftMargin: 6
                }

                PanelRow { visible: root.on; heading: true; text: "Discovered"; Layout.topMargin: 6 }
                Repeater {
                    model: ScriptModel { values: root.on ? root.found : [] }
                    delegate: PanelRow {
                        required property var modelData
                        text: modelData.name
                        detail: root.detail(modelData)
                        onClicked: modelData.pair()
                    }
                }
                PanelLabel {
                    visible: root.on && root.found.length === 0
                    text: root.adapter && root.adapter.discovering ? "searching…" : "nothing found"
                    color: Theme.dim
                    Layout.leftMargin: 6
                }
            }
        }
    }
}
