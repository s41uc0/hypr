import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "controls"

// Bluetooth panel under the bar (the bluetooth icon). Hovering it gives a card with the power switch and
// the paired devices with their battery; pinned it also scans, pairs and forgets.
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

    function scan(on) { if (adapter && adapter.enabled && adapter.discovering !== on) adapter.discovering = on }
    function busy(d) { return d.pairing || d.state === BluetoothDeviceState.Connecting }
    function detail(d) {
        if (d.pairing) return "pairing…"
        if (d.state === BluetoothDeviceState.Connecting) return "connecting…"
        if (d.connected) return d.batteryAvailable ? Math.round(d.battery * 100) + "%" : "connected"
        return ""
    }
    // the kind of device, from BlueZ's icon name
    function glyph(d) {
        const i = d.icon || ""
        return i.startsWith("audio-head") ? Icons.headphones : i.startsWith("audio") ? Icons.speaker
             : i === "input-keyboard" ? Icons.keyboard : i === "input-gaming" ? Icons.game
             : i === "phone" ? Icons.phone : i === "computer" ? Icons.display : Icons.bluetooth
    }

    IpcHandler {
        target: "bluetooth"
        function toggle(): void { BluetoothState.panelOpen = !BluetoothState.panelOpen }
    }

    Connections {
        target: root.adapter
        // powering on while the panel is pinned starts a scan
        function onEnabledChanged() { if (BluetoothState.panelOpen) root.scan(true) }
    }

    Panel {
        id: win
        anchorName: "bt"
        open: BluetoothState.panelOpen
        hoverable: true
        onPinRequested: BluetoothState.panelOpen = true
        onDismissed: BluetoothState.panelOpen = false
        onPinnedChanged: root.scan(pinned)
        padding: 1
        implicitWidth: 310
        implicitHeight: Math.min(520, col.implicitHeight + 2 * (Theme.m + padding))

        component Note: PanelLabel { Layout.leftMargin: Theme.l; Layout.preferredHeight: Theme.control; verticalAlignment: Text.AlignVCenter; color: Theme.dim }
        component Device: ListRow {
            required property var modelData
            readonly property bool busy: root.busy(modelData)
            Layout.fillWidth: true
            text: modelData.name
            icon: root.glyph(modelData)
            iconColor: busy ? Theme.change : modelData.connected ? Theme.live : Theme.dim
            lit: modelData.connected
            detail: root.detail(modelData)
            detailColor: busy ? Theme.change : modelData.connected && !modelData.batteryAvailable ? Theme.live : Theme.dim
        }

        Flickable {
            anchors { fill: parent; topMargin: Theme.m; bottomMargin: Theme.m }
            contentHeight: col.implicitHeight
            interactive: contentHeight > height   // else a click on empty space would not reach a card
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: 0

                RowLayout {
                    Layout.fillWidth: true
                    Layout.preferredHeight: Theme.xxl
                    Layout.leftMargin: Theme.l
                    Layout.rightMargin: Theme.l - 2
                    spacing: Theme.m
                    PanelLabel { text: "Bluetooth"; color: Theme.bright; font.bold: true; Layout.fillWidth: true }
                    Btn {
                        visible: win.pinned && root.on
                        text: root.adapter && root.adapter.discovering ? "scanning…" : "scan"
                        lit: root.adapter !== null && root.adapter.discovering
                        onClicked: {
                            // restart: stop, then start again
                            root.scan(false)
                            restart.restart()
                        }
                    }
                    Switch {
                        visible: root.adapter !== null
                        checked: root.on
                        onToggled: root.adapter.enabled = !root.adapter.enabled
                    }
                }
                Timer { id: restart; interval: 300; onTriggered: if (win.pinned) root.scan(true) }

                Note { visible: root.adapter === null; text: "no bluetooth adapter" }

                // ScriptModel keeps the rows (and the keyboard focus) when the list is sorted again
                Repeater {
                    model: ScriptModel { values: root.on ? root.paired : [] }
                    delegate: Device {
                        action: win.pinned ? "forget" : ""
                        confirm: true
                        onClicked: modelData.connected ? modelData.disconnect() : modelData.connect()
                        onSecondary: modelData.forget()
                    }
                }
                Note { visible: root.on && root.paired.length === 0; text: "no paired devices" }

                ListRow { visible: win.pinned && root.on; Layout.fillWidth: true; heading: true; text: "Discovered" }
                Repeater {
                    model: ScriptModel { values: win.pinned && root.on ? root.found : [] }
                    delegate: Device { onClicked: modelData.pair() }
                }
                Note {
                    visible: win.pinned && root.on && root.found.length === 0
                    text: root.adapter && root.adapter.discovering ? "searching…" : "nothing found"
                }
            }
        }
    }
}
