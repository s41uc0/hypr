import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Bluetooth panel under the bar (click the bluetooth icon): power switch, paired and discovered devices.
// Scans while it is open.
Scope {
    id: root

    readonly property var adapter: Bluetooth.defaultAdapter
    readonly property var all: adapter ? adapter.devices.values : []
    readonly property var paired: all.filter(d => d.paired || d.bonded)
                                     .sort((a, b) => (b.connected - a.connected) || a.name.localeCompare(b.name))
    readonly property var found: all.filter(d => !d.paired && !d.bonded && d.name !== "")
                                    .sort((a, b) => a.name.localeCompare(b.name))

    function scan(on) { if (adapter && adapter.enabled) adapter.discovering = on }

    IpcHandler {
        target: "bluetooth"
        function toggle(): void { BluetoothState.panelOpen = !BluetoothState.panelOpen }
    }

    Connections {
        target: root.adapter
        // powering on while the panel is open starts a scan
        function onEnabledChanged() { if (BluetoothState.panelOpen) root.scan(true) }
    }

    // clicking anywhere else closes the panel
    HyprlandFocusGrab {
        windows: [win]
        active: BluetoothState.panelOpen
        onCleared: BluetoothState.panelOpen = false
    }

    PanelWindow {
        id: win
        visible: BluetoothState.panelOpen
        anchors { top: true; left: BarAnchor.has("bt"); right: !BarAnchor.has("bt") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("bt", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 340
        implicitHeight: 380
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: {
            root.scan(visible)
            if (visible) { keys.forceActiveFocus(); Qt.callLater(win.focusFirst) }
        }

        // keyboard: arrows move between controls, Enter or Space presses one, delete is a right click
        function focusFirst() {
            const n = keys.nextItemInFocusChain(true)
            if (n && n !== keys) n.forceActiveFocus()
        }
        function nav(item, e) {
            if (e.key === Qt.Key_Down || e.key === Qt.Key_Right) { const n = item.nextItemInFocusChain(true); if (n) n.forceActiveFocus(); e.accepted = true }
            else if (e.key === Qt.Key_Up || e.key === Qt.Key_Left) { const n = item.nextItemInFocusChain(false); if (n) n.forceActiveFocus(); e.accepted = true }
        }
        function activate(e) { return e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space }
        // scroll the panel so the focused control is in view
        function reveal(item) {
            let f = item.parent
            while (f && f.contentY === undefined) f = f.parent
            if (!f) return
            const y = item.mapToItem(f.contentItem, 0, 0).y
            if (y < f.contentY) f.contentY = Math.max(0, y - 8)
            else if (y + item.height > f.contentY + f.height) f.contentY = y + item.height - f.height + 8
        }

        component Label: Text {
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            elide: Text.ElideRight
        }
        component Btn: Rectangle {
            id: btn
            property alias text: t.text
            property bool lit: false
            signal clicked
            implicitWidth: t.implicitWidth + 16
            implicitHeight: 24
            color: lit ? Theme.accent : (m.containsMouse ? Theme.line : Theme.bgAlt)
            border.color: activeFocus ? Theme.bright : "transparent"
            border.width: 1
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(btn)
            Keys.onPressed: e => {
                if (win.activate(e)) { btn.clicked(); e.accepted = true }
                else win.nav(btn, e)
            }
            Label { id: t; anchors.centerIn: parent; color: btn.lit ? Theme.bg : Theme.text }
            MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; onClicked: btn.clicked() }
        }
        component Entry: Rectangle {
            id: row
            property alias text: l.text
            property string detail: ""
            property bool lit: false
            signal clicked
            signal secondary
            Layout.fillWidth: true
            implicitHeight: 28
            color: m.containsMouse || activeFocus ? Theme.bgAlt : "transparent"
            border.color: activeFocus ? Theme.accent : "transparent"
            border.width: 1
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(row)
            Keys.onPressed: e => {
                if (win.activate(e)) { row.clicked(); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { row.secondary(); e.accepted = true }
                else win.nav(row, e)
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                spacing: 8
                Label { id: l; Layout.fillWidth: true; color: row.lit ? Theme.bright : Theme.text; font.bold: row.lit }
                Label { text: row.detail; color: Theme.dim }
            }
            MouseArea {
                id: m
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => mouse.button === Qt.RightButton ? row.secondary() : row.clicked()
            }
        }

        function detail(d) {
            if (d.pairing) return "pairing…"
            if (d.state === BluetoothDeviceState.Connecting) return "connecting…"
            if (d.connected) return d.batteryAvailable ? Math.round(d.battery * 100) + "%" : "connected"
            return ""
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            FocusScope {
                id: keys
                anchors.fill: parent
                Keys.onPressed: e => { if (e.key === Qt.Key_Down || e.key === Qt.Key_Up || e.key === Qt.Key_Left || e.key === Qt.Key_Right) { win.focusFirst(); e.accepted = true } }
                Keys.onEscapePressed: BluetoothState.panelOpen = false

                Flickable {
                    anchors { fill: parent; margins: 12 }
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
                            Label { text: "Bluetooth"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                            Btn {
                                visible: root.adapter !== null && root.adapter.enabled
                                text: root.adapter && root.adapter.discovering ? "scanning…" : "scan"
                                lit: root.adapter !== null && root.adapter.discovering
                                onClicked: {
                                    // restart: stop, then start again
                                    root.adapter.discovering = false
                                    restart.restart()
                                }
                            }
                            Btn {
                                text: root.adapter && root.adapter.enabled ? "on" : "off"
                                lit: root.adapter !== null && root.adapter.enabled
                                onClicked: if (root.adapter) root.adapter.enabled = !root.adapter.enabled
                            }
                        }
                        Timer { id: restart; interval: 300; onTriggered: root.scan(true) }

                        Label {
                            visible: root.adapter === null
                            text: "no bluetooth adapter"
                            color: Theme.dim
                        }
                        Label {
                            visible: root.adapter !== null && !root.adapter.enabled
                            text: "bluetooth is off"
                            color: Theme.dim
                        }

                        Label {
                            visible: root.adapter !== null && root.adapter.enabled
                            text: "Paired"
                            color: Theme.dim
                            Layout.topMargin: 6
                        }
                        Repeater {
                            model: root.adapter && root.adapter.enabled ? root.paired : []
                            delegate: Entry {
                                required property var modelData
                                text: modelData.name
                                lit: modelData.connected
                                detail: win.detail(modelData)
                                onClicked: modelData.connected ? modelData.disconnect() : modelData.connect()
                                onSecondary: modelData.forget()
                            }
                        }
                        Label {
                            visible: root.adapter !== null && root.adapter.enabled && root.paired.length === 0
                            text: "no paired devices"
                            color: Theme.dim
                            font.pixelSize: Theme.fontSize - 2
                        }

                        Label {
                            visible: root.adapter !== null && root.adapter.enabled
                            text: "Discovered"
                            color: Theme.dim
                            Layout.topMargin: 6
                        }
                        Repeater {
                            model: root.adapter && root.adapter.enabled ? root.found : []
                            delegate: Entry {
                                required property var modelData
                                text: modelData.name
                                detail: win.detail(modelData)
                                onClicked: modelData.pair()
                            }
                        }
                        Label {
                            visible: root.adapter !== null && root.adapter.enabled && root.found.length === 0
                            text: root.adapter && root.adapter.discovering ? "searching…" : "nothing found"
                            color: Theme.dim
                            font.pixelSize: Theme.fontSize - 2
                        }

                        Label {
                            visible: root.adapter !== null && root.adapter.enabled
                            text: "click: connect, disconnect or pair, right click: forget"
                            color: Theme.dim
                            font.pixelSize: Theme.fontSize - 2
                            Layout.topMargin: 6
                        }
                    }
                }
            }
        }
    }
}
