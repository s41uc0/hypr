import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Bluetooth
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import Quickshell.Services.UPower
import Quickshell.Services.SystemTray
import QtQuick.Shapes
import QtQuick
import QtQuick.Layouts
import QtQuick.Effects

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
        // with several screens each bar has its own workspaces: the ones on this screen, and the one it shows
        readonly property var mon: Hyprland.monitorFor(modelData)
        readonly property int shownId: DisplayState.multi && mon && mon.activeWorkspace ? mon.activeWorkspace.id : focusedId
        readonly property var wsIds: {
            if (!DisplayState.multi || !mon) return Array.from({ length: Math.max(5, highestWs) }, (_, i) => i + 1)
            const ids = Hyprland.workspaces.values.filter(w => w.id > 0 && w.monitor && w.monitor.name === mon.name).map(w => w.id)
            if (shownId > 0 && !ids.includes(shownId)) ids.push(shownId)
            return ids.sort((a, b) => a - b)
        }

        PwObjectTracker { objects: [bar.sink] }

        SystemClock { id: clock; precision: SystemClock.Minutes }

        // middle: date and time
        Text {
            id: clockText
            anchors.centerIn: parent
            text: bar.submap === "resize" ? "RESIZE" : Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
            color: Theme.bright
            font.family: Theme.barFont
            font.pixelSize: Theme.fontSize
            MouseArea { anchors.fill: parent; onClicked: CalendarState.open = !CalendarState.open }
        }

        // hovering the date and time slides the clipboard, bluetooth and notifications out to its left and the
        // tray icons (app indicators) out to its right
        Item {
            id: mid
            anchors.fill: parent
            readonly property bool show: midHover.hovered || hideDelay.running || peek
            // SUPER held for a moment (not just tapped in a shortcut)
            property bool peek: false
            Timer { interval: 250; running: BarAnchor.peek; onTriggered: mid.peek = true }
            Connections { target: BarAnchor; function onPeekChanged() { if (!BarAnchor.peek) mid.peek = false } }
            Timer { id: hideDelay; interval: 400 }
            Connections { target: midHover; function onHoveredChanged() { if (!midHover.hovered) hideDelay.restart() } }
            // the hover area: the slide-outs and the clock with some room around it
            Item {
                id: zone
                x: leftSlide.x - 14
                width: rightSlide.x + rightSlide.width + 14 - x
                height: parent.height
                HoverHandler { id: midHover }
            }
            Item {
                id: leftSlide
                x: clockText.x - 14 - width
                height: parent.height
                width: mid.show ? leftRow.implicitWidth : 0
                clip: true
                opacity: mid.show ? 1 : 0
                visible: width > 0
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180 } }
                RowLayout {
                    id: leftRow
                    anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
                    spacing: 0
                Stat {
                    text: ""
                    color: ClipState.panelOpen ? Theme.bright : Theme.dim
                    font.pixelSize: 18
                    opacity: 0.8
                    MouseArea {
                        anchors.fill: parent
                        onClicked: { BarAnchor.set("clip", mapToItem(null, width / 2, 0).x); ClipState.panelOpen = !ClipState.panelOpen }
                    }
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
                    MouseArea { anchors.fill: parent; onClicked: { BarAnchor.set("bt", mapToItem(null, width / 2, 0).x); BluetoothState.panelOpen = !BluetoothState.panelOpen } }
                }

                Stat {
                    text: bellSrc.text
                    color: Notifs.count > 0 ? Theme.bright : Theme.dim
                    font.pixelSize: 18
                    opacity: 0.8
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Notifs.centreOpen = !Notifs.centreOpen
                    }
                }

                }
            }
            // the song recogniser, next to the clock. One shape that changes: the note, a ring going round while it
            // searches (with "searching" lit from left to right), then the album cover. Ease only, no bounce.
            Item {
                id: songItem
                readonly property bool scanning: SongState.scanning
                readonly property bool art: !scanning && SongState.title !== "" && songCover.status === Image.Ready
                // only there while there is a song or a search; else it comes out with the slide-outs (hover, SUPER)
                readonly property bool shown: mid.show || scanning || SongState.title !== "" || SongState.open
                x: clockText.x + clockText.width + 8
                width: shown ? songRow.width + 8 : 0
                opacity: shown ? 1 : 0
                visible: width > 0
                Behavior on opacity { NumberAnimation { duration: 250 } }
                height: parent.height
                clip: true
                Behavior on width { NumberAnimation { duration: 420; easing.type: Easing.InOutCubic } }
                Row {
                    id: songRow
                    x: 4
                    spacing: 6
                    anchors.verticalCenter: parent.verticalCenter

                    Item {
                        width: 22; height: 22
                        anchors.verticalCenter: parent.verticalCenter
                        // the note melts away into the ring and comes back out of it
                        Text {
                            anchors.centerIn: parent
                            text: "♪"
                            color: SongState.open || SongState.auto ? Theme.bright : Theme.dim
                            font.family: Theme.barFont; font.pixelSize: 18
                            opacity: songItem.scanning || songItem.art ? 0 : 0.8
                            scale: songItem.scanning || songItem.art ? 0.3 : 1
                            rotation: songItem.scanning ? 120 : 0
                            Behavior on opacity { NumberAnimation { duration: 260 } }
                            Behavior on scale { NumberAnimation { duration: 320; easing.type: Easing.InOutCubic } }
                            Behavior on rotation { NumberAnimation { duration: 320; easing.type: Easing.InOutCubic } }
                        }
                        // the ring: an arc that grows and shrinks as it turns, around a breathing dot
                        Item {
                            id: ring
                            anchors.fill: parent
                            opacity: songItem.scanning ? 1 : 0
                            scale: songItem.scanning ? 1 : (songItem.art ? 1.15 : 0.4)
                            visible: opacity > 0
                            Behavior on opacity { NumberAnimation { duration: 300 } }
                            Behavior on scale { NumberAnimation { duration: 380; easing.type: Easing.InOutCubic } }
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                RotationAnimator on rotation { running: ring.visible; from: 0; to: 360; duration: 1100; loops: Animation.Infinite }
                                ShapePath {
                                    strokeColor: Theme.bright; strokeWidth: 2; fillColor: "transparent"; capStyle: ShapePath.RoundCap
                                    PathAngleArc {
                                        id: arc
                                        centerX: 11; centerY: 11; radiusX: 8.5; radiusY: 8.5; startAngle: 0; sweepAngle: 40
                                        SequentialAnimation on sweepAngle {
                                            running: ring.visible; loops: Animation.Infinite
                                            NumberAnimation { from: 40; to: 280; duration: 800; easing.type: Easing.InOutSine }
                                            NumberAnimation { from: 280; to: 40; duration: 800; easing.type: Easing.InOutSine }
                                        }
                                    }
                                }
                            }
                            Rectangle {
                                anchors.centerIn: parent
                                width: 6; height: 6; radius: 3; color: Theme.bright
                                SequentialAnimation on opacity {
                                    running: ring.visible; loops: Animation.Infinite
                                    NumberAnimation { from: 0.25; to: 1; duration: 650; easing.type: Easing.InOutSine }
                                    NumberAnimation { from: 1; to: 0.25; duration: 650; easing.type: Easing.InOutSine }
                                }
                            }
                        }
                        // the cover: opens out of the ring as a circle and settles into a rounded square
                        ClippingRectangle {
                            anchors.fill: parent
                            color: "transparent"
                            radius: songItem.art ? 5 : 11
                            opacity: songItem.art ? 1 : 0
                            scale: songItem.art ? 1 : 0.6
                            Behavior on radius { NumberAnimation { duration: 600; easing.type: Easing.InOutCubic } }
                            Behavior on opacity { NumberAnimation { duration: 340 } }
                            Behavior on scale { NumberAnimation { duration: 450; easing.type: Easing.OutCubic } }
                            Image {
                                id: songCover
                                anchors.fill: parent
                                sourceSize: Qt.size(44, 44)
                                source: SongState.cover
                                fillMode: Image.PreserveAspectCrop
                            }
                        }
                    }

                    // "searching", with a glow that runs through the letters
                    Row {
                        id: searching
                        visible: songItem.scanning
                        anchors.verticalCenter: parent.verticalCenter
                        property real glow: -3
                        NumberAnimation on glow { running: searching.visible; from: -3; to: 12; duration: 1500; loops: Animation.Infinite }
                        Repeater {
                            model: "searching".split("")
                            delegate: Text {
                                required property string modelData
                                required property int index
                                readonly property real lit: Math.exp(-Math.pow(index - searching.glow, 2) / 3)
                                text: modelData
                                color: Theme.bright
                                opacity: 0.3 + 0.7 * lit
                                style: Text.Raised
                                styleColor: Qt.rgba(1, 1, 1, 0.35 * lit)
                                font.family: Theme.barFont; font.pixelSize: 11
                            }
                        }
                    }
                    Column {
                        visible: !songItem.scanning && SongState.title !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 450 } }
                        Text {
                            width: Math.min(implicitWidth, 220); elide: Text.ElideRight
                            text: SongState.title
                            color: Theme.bright; font.family: Theme.barFont; font.pixelSize: 11; font.bold: true
                        }
                        Text {
                            width: Math.min(implicitWidth, 220); elide: Text.ElideRight
                            text: SongState.artist
                            color: Theme.text; font.family: Theme.barFont; font.pixelSize: 9
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        BarAnchor.set("song", mapToItem(null, width / 2, 0).x)
                        if (mouse.button === Qt.RightButton) SongState.open = !SongState.open
                        else SongState.scan()
                    }
                }
            }

            Item {
                id: rightSlide
                x: songItem.shown ? songItem.x + songItem.width + 6 : clockText.x + clockText.width + 14
                Behavior on x { NumberAnimation { duration: 250; easing.type: Easing.OutCubic } }
                height: parent.height
                width: mid.show ? rightRow.implicitWidth : 0
                clip: true
                opacity: mid.show ? 1 : 0
                visible: width > 0
                Behavior on width { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: 180 } }
                RowLayout {
                    id: rightRow
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    spacing: 0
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
                        MonoIcon {
                            anchors.centerIn: parent
                            size: 20
                            name: tray.modelData.icon
                            opacity: 0.7
                        }
                    }
                }

                }
            }
        }

        // left: workspaces (at least 5, more when you use them)
        RowLayout {
            anchors { left: parent.left; top: parent.top; bottom: parent.bottom; leftMargin: 6 }
            spacing: 0
            Repeater {
                model: bar.wsIds
                delegate: Item {
                    id: ws
                    required property int modelData
                    readonly property int wsId: modelData
                    readonly property bool active: bar.shownId === wsId
                    // the icon of the first app opened here (from its desktop entry), the number when empty
                    readonly property var app: bar.firstApp[wsId]
                    readonly property var entry: app ? DesktopEntries.heuristicLookup(app.name) : null
                    Layout.preferredWidth: app ? 38 : 26
                    Layout.fillHeight: true

                    MonoIcon {
                        visible: ws.app !== undefined
                        anchors { verticalCenter: parent.verticalCenter; left: parent.left; leftMargin: 4 }
                        size: 16
                        opacity: ws.active ? 1 : 0.65
                        name: ws.entry ? ws.entry.icon : (ws.app ? ws.app.name.toLowerCase() : "")
                    }
                    // the number small beside the icon, so a workspace is known by it also when it shows an icon
                    Text {
                        visible: ws.app !== undefined
                        anchors { left: parent.left; leftMargin: 22; bottom: parent.bottom; bottomMargin: 5 }
                        text: ws.wsId
                        color: ws.active ? Theme.bright : Theme.dim
                        font.family: Theme.barFont
                        font.pixelSize: 9
                    }
                    Text {
                        id: label
                        visible: ws.app === undefined
                        anchors.centerIn: parent
                        text: ws.wsId
                        color: ws.active ? Theme.bright : Theme.dim
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize - 1
                    }
                    Rectangle {
                        visible: ws.active
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                        height: 2
                        color: Theme.accent
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: Quickshell.execDetached(["hyprctl", "eval", "goto_workspace(" + ws.wsId + ")"])
                    }
                }
            }
        }

        // right, left to right: network, volume, battery (clipboard, bluetooth, notifications and the tray slide out beside the clock);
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
                opacity: 0.8
                MouseArea {
                    anchors.fill: parent
                    onClicked: Notifs.centreOpen = !Notifs.centreOpen
                }
            }

            // NPO Radio 2 Top 2000: song on air and its number; click plays/stops it (mpv)
            Rectangle {
                id: top2000Pill
                visible: Top2000State.season || Top2000State.playing   // still there to stop it after midnight
                Layout.fillHeight: true
                Layout.topMargin: 5
                Layout.bottomMargin: 5
                implicitWidth: top2000Text.implicitWidth
                radius: 4
                // listening: filled NPO Radio 2 red; otherwise just the red outline
                color: Top2000State.playing ? "#e6001e" : "transparent"
                border.color: "#e6001e"
                border.width: 2
                Text {
                    id: top2000Text
                    anchors.fill: parent
                    text: Top2000State.number !== "" ? "#" + Top2000State.number : "Top 2000"
                    color: "#ffffff"
                    font.family: Theme.barFont
                    font.pixelSize: 14
                    font.weight: Font.Bold
                    leftPadding: 10
                    rightPadding: 10
                    horizontalAlignment: Text.AlignHCenter
                    verticalAlignment: Text.AlignVCenter
                }
                MouseArea {
                    anchors.fill: parent
                    onClicked: {
                        Top2000State.anchorX = top2000Pill.mapToItem(null, top2000Pill.width / 2, 0).x
                        Top2000State.open = !Top2000State.open
                    }
                }
            }

            // running tasks (hypr-progress): count and overall percent, green or red for a moment when one ends
            Stat {
                visible: ProgressState.tasks.length > 0
                text: "" + (ProgressState.activeCount > 0
                    ? " " + ProgressState.activeCount + (ProgressState.overallPct >= 0 ? "  " + Math.floor(ProgressState.overallPct) + "%" : "")
                    : "")
                color: ProgressState.flash !== "" || ProgressState.panelOpen || ProgressState.activeCount > 0 ? Theme.bright : Theme.dim
                font.pixelSize: 18
                opacity: 0.8
                MouseArea {
                    anchors.fill: parent
                    onClicked: { BarAnchor.set("progress", mapToItem(null, width / 2, 0).x); ProgressState.panelOpen = !ProgressState.panelOpen }
                }
            }

            Item {
                Layout.leftMargin: 12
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
                        else { BarAnchor.set("audio", mapToItem(null, width / 2, 0).x); AudioState.panelOpen = !AudioState.panelOpen }
                    }
                    onWheel: w => {
                        if (!bar.sink || !bar.sink.audio) return
                        const v = bar.sink.audio.volume + (w.angleDelta.y > 0 ? 0.05 : -0.05)
                        bar.sink.audio.volume = Math.max(0, Math.min(2, v))
                    }
                }
            }

            // the network panel: wifi signal and name, then T (tailscale) and M (mullvad) while those are up
            Item {
                Layout.leftMargin: 12
                implicitWidth: netRow.width + 8
                Layout.fillHeight: true
                HoverHandler { id: netHover }
                Row {
                    id: netRow
                    spacing: 5
                    anchors.centerIn: parent
                    StatIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        width: 18; height: 18
                        kind: "wifi"
                        level: Net.wifiOn && Net.wifiSsid !== "" ? Net.wifiSignal : -1
                        color: Net.wifiSsid !== "" ? Theme.text : Theme.dim
                    }
                    Text {
                        visible: netHover.hovered && Net.wifiSsid !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        text: Net.wifiSsid
                        color: Theme.text; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                    }
                    Text {
                        visible: netHover.hovered && Net.tailscaleUp
                        anchors.verticalCenter: parent.verticalCenter
                        text: "T"; color: Theme.bright; font.family: Theme.barFont; font.pixelSize: Theme.fontSize; font.bold: true
                    }
                    Text {
                        visible: netHover.hovered && Net.mullvadUp
                        anchors.verticalCenter: parent.verticalCenter
                        text: "M"; color: Theme.bright; font.family: Theme.barFont; font.pixelSize: Theme.fontSize; font.bold: true
                    }
                }
                MouseArea { anchors.fill: parent; onClicked: { BarAnchor.set("net", mapToItem(null, width / 2, 0).x); Net.panelOpen = !Net.panelOpen } }
            }

            Row {
                id: batRow
                readonly property var bat: UPower.displayDevice
                visible: bat && bat.isPresent
                spacing: 3
                Layout.leftMargin: 4
                Layout.rightMargin: 4
                Layout.alignment: Qt.AlignVCenter
                HoverHandler { id: batHover }
                StatIcon {
                    width: 18; height: 18
                    kind: "battery"
                    level: batRow.bat ? batRow.bat.percentage : 0
                    charging: batRow.bat ? batRow.bat.state === UPowerDeviceState.Charging : false
                    color: charging ? Theme.bright : batRow.bat && batRow.bat.percentage < 0.15 ? Theme.bright : Theme.text
                    anchors.verticalCenter: parent.verticalCenter
                }
                Text {
                    visible: batHover.hovered
                    text: batRow.bat ? Math.round(batRow.bat.percentage * 100) + "%" : ""
                    color: Theme.text
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            // displays and cast panel, last at the right end; lit while casting
            Item {
                implicitWidth: 28
                Layout.fillHeight: true
                MonoIcon {
                    anchors.centerIn: parent
                    size: 18
                    name: "video-display"
                    color: CastState.casting ? Theme.accent : Theme.text
                    opacity: DisplayState.panelOpen || CastState.casting ? 1 : 0.7
                }
                MouseArea { anchors.fill: parent; onClicked: { BarAnchor.set("display", mapToItem(null, width / 2, 0).x); CastState.openCast(); DisplayState.panelOpen = !DisplayState.panelOpen } }
            }

        }
    }
}
