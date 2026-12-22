import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import QtQuick
import QtQuick.Layouts

Variants {
    // after the spectrogram surface is mapped (SpectrumState), so the text is stacked above it
    model: SpectrumState.ready ? Quickshell.screens : []

    PanelWindow {
        id: bar
        required property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: Theme.barHeight
        color: submap === "resize" ? "#bf616a" : "transparent"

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
            MouseArea { anchors.fill: parent; onClicked: CalendarState.open = !CalendarState.open }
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

        // right, left to right: clipboard, tray, network, bluetooth, volume, battery, notifications;
        // the stats are on the desktop (DesktopStats.qml)
        RowLayout {
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: 6 }
            spacing: 0

            // NOTE: hidden leftover of the notifications button, which now sits at the right end
            // (last in this row) and only reuses bellSrc.text. TODO: move the bell glyph
            // (U+F0F3) and the count text into that button and delete this block.
            Stat {
                id: bellSrc
                visible: false
                text: "" + (Notifs.count > 0 ? " " + Notifs.count : "")
                color: Notifs.count > 0 ? Theme.bright : Theme.dim
                font.pixelSize: 18
                MouseArea {
                    anchors.fill: parent
                    onClicked: Notifs.centreOpen = !Notifs.centreOpen
                }
            }

            // running tasks (hypr-progress): count and overall percent, green or red for a moment when one ends
            Stat {
                visible: ProgressState.tasks.length > 0
                text: "" + (ProgressState.activeCount > 0
                    ? " " + ProgressState.activeCount + (ProgressState.overallPct >= 0 ? "  " + Math.floor(ProgressState.overallPct) + "%" : "")
                    : "")
                color: ProgressState.flash === "failed" ? "#bf616a" : ProgressState.flash === "done" ? "#a3be8c"
                     : ProgressState.panelOpen || ProgressState.activeCount > 0 ? Theme.bright : Theme.dim
                font.pixelSize: 18
                MouseArea {
                    anchors.fill: parent
                    onClicked: ProgressState.panelOpen = !ProgressState.panelOpen
                }
            }

            Stat {
                text: ""
                color: ClipState.panelOpen ? Theme.bright : Theme.dim
                font.pixelSize: 18
                MouseArea {
                    anchors.fill: parent
                    onClicked: ClipState.panelOpen = !ClipState.panelOpen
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
                        implicitSize: 18
                        source: tray.modelData.icon
                    }
                }
            }

            // one icon for the network panel: wifi signal, green while a vpn is up
            Item {
                implicitWidth: 28
                Layout.fillHeight: true
                StatIcon {
                    anchors.centerIn: parent
                    width: 18; height: 18
                    kind: "wifi"
                    level: Net.wifiOn && Net.wifiSsid !== "" ? Net.wifiSignal : -1
                    color: Net.mullvadUp || Net.tailscaleUp ? "#a3be8c" : (Net.wifiSsid !== "" ? Theme.text : Theme.dim)
                }
                MouseArea { anchors.fill: parent; onClicked: Net.panelOpen = !Net.panelOpen }
            }

            // bluetooth: lit while a device is connected, dim when the adapter is off
            Item {
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: adapter !== null && adapter.enabled
                readonly property bool linked: on && adapter.devices.values.some(d => d.connected)
                implicitWidth: 28
                Layout.fillHeight: true
                visible: adapter !== null
                StatIcon {
                    anchors.centerIn: parent
                    width: 18; height: 18
                    kind: "bluetooth"
                    level: parent.on ? 1 : -1
                    color: parent.linked ? Theme.bright : (parent.on ? Theme.text : Theme.dim)
                }
                MouseArea { anchors.fill: parent; onClicked: BluetoothState.panelOpen = !BluetoothState.panelOpen }
            }

            Item {
                readonly property bool muted: !bar.sink || !bar.sink.audio || bar.sink.audio.muted
                implicitWidth: volRow.width + 8
                Layout.fillHeight: true
                Row {
                    id: volRow
                    spacing: 3
                    anchors.centerIn: parent
                    StatIcon { width: 18; height: 18; kind: "volume"; muted: parent.parent.muted; level: bar.sink && bar.sink.audio ? bar.sink.audio.volume : 0; color: parent.parent.muted ? Theme.dim : Theme.text; anchors.verticalCenter: parent.verticalCenter }
                    Text {
                        text: bar.sink && bar.sink.audio && !bar.sink.audio.muted ? Math.round(bar.sink.audio.volume * 100) + "%" : ""
                        visible: text !== ""
                        color: Theme.text
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }
                // click: the audio panel, middle click: mute, wheel: volume
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.MiddleButton) { if (bar.sink && bar.sink.audio) bar.sink.audio.muted = !bar.sink.audio.muted }
                        else AudioState.panelOpen = !AudioState.panelOpen
                    }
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
                    width: 18; height: 18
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

            Stat {
                text: bellSrc.text
                color: Notifs.count > 0 ? Theme.bright : Theme.dim
                font.pixelSize: 18
                MouseArea {
                    anchors.fill: parent
                    onClicked: Notifs.centreOpen = !Notifs.centreOpen
                }
            }
        }
    }
}
