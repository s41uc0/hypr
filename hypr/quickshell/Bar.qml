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
import "controls"

Variants {
    // after the spectrogram surface is mapped (SpectrumState), so the text is stacked above it
    model: SpectrumState.ready ? Quickshell.screens : []

    PanelWindow {
        id: bar
        required property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: Theme.barHeight
        color: submap === "session" ? Theme.red : "transparent"

        property string submap: ""
        // a keyboard mode (submap): the clock says which, with its keys. Session also turns the bar red.
        readonly property string modeName: submap === "resize" ? "RESIZE   \u2190 \u2191 \u2193 \u2192   Return / Esc"
            : submap === "session" ? "SESSION   L lock   SHIFT+E exit   SHIFT+R reboot   SHIFT+S power off"
            : submap.toUpperCase()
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

        // middle: date and time, on its left the bell and further out displays and cast, what is playing on its right (tucked
        // away until they matter). Hovering there also slides out the clipboard further left and the tray icons further right.
        Item {
            id: mid
            anchors.fill: parent
            readonly property bool show: over || hideDelay.running || peek
            // the clock and the slide-outs, with some room around them. Asked of the handler on the whole
            // middle: a handler on an item under the others would not see the pointer over them.
            readonly property bool over: midHover.hovered && midHover.point.position.x >= leftSlide.x - Theme.xl
                && midHover.point.position.x <= rightSlide.x + rightSlide.width + Theme.xl
            HoverHandler { id: midHover }
            // SUPER held for a moment (not just tapped in a shortcut)
            property bool peek: false
            Timer { interval: 250; running: BarAnchor.peek; onTriggered: mid.peek = true }
            Connections { target: BarAnchor; function onPeekChanged() { if (!BarAnchor.peek) mid.peek = false } }
            Timer { id: hideDelay; interval: 400 }
            onOverChanged: if (!over) hideDelay.restart()
            BarItem {
                id: clockItem
                name: "calendar"
                x: Math.round((parent.width - width) / 2)
                height: parent.height
                lit: CalendarState.open
                onClicked: CalendarState.open = !CalendarState.open
                Rectangle {
                    // a mode other than session stands out on its own block
                    readonly property bool block: bar.submap !== "" && bar.submap !== "session"
                    implicitWidth: clockText.implicitWidth + (block ? 2 * Theme.m : 0)
                    implicitHeight: 24
                    color: block ? Theme.change : "transparent"
                    Text {
                        id: clockText
                        anchors.centerIn: parent
                        text: bar.modeName !== "" ? bar.modeName : Qt.formatDateTime(clock.date, "ddd d MMM  HH:mm")
                        color: parent.block ? Theme.accentInk : Theme.bright
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.Medium
                    }
                }
            }

            BarItem {
                id: bellItem
                name: "notifications"
                x: clockItem.x - width
                height: parent.height
                padding: 0
                tucked: !(mid.show || Notifs.unread > 0 || Notifs.centreOpen)
                lit: Notifs.centreOpen
                onClicked: Notifs.centreOpen = !Notifs.centreOpen
                Item {
                    implicitWidth: 36
                    implicitHeight: bar.height
                    Icon { anchors.centerIn: parent; path: Icons.bell; size: 17; color: Theme.bright }
                    Badge { x: 18; y: 3; count: Notifs.unread }
                }
            }

            Item {
                id: leftSlide
                x: displayItem.x - width
                height: parent.height
                width: clip.implicitWidth
                BarItem {
                    id: clip
                    height: parent.height
                    tucked: !mid.show
                    // Vicinae's history: it leaves out what a password manager copies
                    onClicked: Quickshell.execDetached(["vicinae", "cmd", "launch", "clipboard:history"])
                    Icon { path: Icons.copy; size: 16; color: Theme.dim }
                }
            }

            BarItem {
                id: castItem
                name: "cast"
                x: bellItem.x - width
                height: parent.height
                tucked: !(mid.show || CastState.casting || CastState.panelOpen)
                plain: CastState.casting    // the green icon says it
                onClicked: CastState.toggle()
                // orange while connecting, green while live
                Icon {
                    path: Icons.cast
                    size: 17
                    color: CastState.connecting ? Theme.change : CastState.casting ? Theme.live : Theme.bright
                }
            }

            // what is playing, next to the clock (the recognised song, else a playing program). One shape that changes: the note, a ring going round while it
            // searches (with "searching" lit from left to right), then the album cover. Ease only, no bounce.
            Item {
                id: songItem
                readonly property bool scanning: SongState.scanning
                readonly property bool art: !scanning && SongState.shownTitle !== "" && songCover.status === Image.Ready
                // only there while there is a song or a search; else it comes out with the slide-outs (hover, SUPER)
                readonly property bool shown: mid.show || scanning || SongState.shownTitle !== "" || SongState.open
                x: clockItem.x + clockItem.width
                width: shown ? songRow.width + Theme.m + 4 : 0
                opacity: shown ? 1 : 0
                visible: width > 0
                Behavior on opacity { NumberAnimation { duration: 250 } }
                height: parent.height
                clip: true
                Behavior on width { NumberAnimation { duration: 420; easing.type: Easing.InOutCubic } }
                Row {
                    id: songRow
                    x: Theme.m   // as far from the clock as the cast icon is on its other side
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
                                source: SongState.shownCover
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
                        visible: !songItem.scanning && SongState.shownTitle !== ""
                        anchors.verticalCenter: parent.verticalCenter
                        opacity: visible ? 1 : 0
                        Behavior on opacity { NumberAnimation { duration: 450 } }
                        // gives way to the right-hand row, leaving space for the tray that follows
                        readonly property real room: Math.max(60, Math.min(220, status.x - songItem.x - 40
                            - rightRow.implicitWidth))
                        id: songText
                        Text {
                            width: Math.min(implicitWidth, songText.room); elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: SongState.shownTitle
                            color: Theme.bright; font.family: Theme.barFont; font.pixelSize: 11; font.bold: true
                        }
                        Text {
                            width: Math.min(implicitWidth, songText.room); elide: Text.ElideRight
                            textFormat: Text.PlainText
                            text: SongState.shownArtist
                            color: Theme.text; font.family: Theme.barFont; font.pixelSize: 9
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    acceptedButtons: Qt.LeftButton | Qt.RightButton
                    onClicked: mouse => {
                        if (mouse.button === Qt.RightButton) SongState.open = !SongState.open
                        else SongState.scan()
                    }
                }
                BarSlot { name: "song" }
            }

            // displays: tucked away like the other slide-outs, also with one screen
            BarItem {
                id: displayItem
                name: "display"
                x: castItem.x - width
                height: parent.height
                tucked: !(mid.show || DisplayState.panelOpen)
                lit: DisplayState.panelOpen
                onClicked: {
                    if (DisplayState.panelOpen) DisplayState.panelOpen = false
                    else CastState.show("displays")
                }
                Icon { path: Icons.display; size: 17; color: Theme.bright }
            }

            Item {
                id: rightSlide
                x: songItem.x + songItem.width
                height: parent.height
                width: mid.show ? Math.max(0, Math.min(rightRow.implicitWidth, status.x - x)) : 0
                clip: true
                opacity: mid.show ? 1 : 0
                visible: width > 0
                Behavior on width { NumberAnimation { duration: Theme.openMs; easing.type: Easing.OutCubic } }
                Behavior on opacity { NumberAnimation { duration: Theme.openMs } }
                RowLayout {
                    id: rightRow
                    anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
                    spacing: 0
                    Repeater {
                        model: SystemTray.items
                        delegate: MouseArea {
                            id: tray
                            required property var modelData
                            Layout.preferredWidth: 34
                            Layout.fillHeight: true
                            acceptedButtons: Qt.LeftButton | Qt.RightButton
                            hoverEnabled: true
                            onClicked: mouse => {
                                if (mouse.button === Qt.LeftButton) modelData.activate()
                                else if (modelData.hasMenu) {
                                    const p = mapToItem(null, 0, height)
                                    modelData.display(bar, p.x, p.y)
                                }
                            }
                            Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.text, tray.containsMouse ? 0.18 : 0) }
                            MonoIcon {
                                anchors.centerIn: parent
                                size: 18
                                name: tray.modelData.icon
                                opacity: 0.8
                            }
                        }
                    }
                }
            }
        }

        // left: workspaces (at least 5, more when you use them); the line slides to the one shown
        Item {
            id: spaces
            x: Theme.s
            height: parent.height
            width: spaceRow.width
            readonly property int cell: 34
            readonly property int at: bar.wsIds.indexOf(bar.shownId)
            Row {
                id: spaceRow
                height: parent.height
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
                        width: spaces.cell
                        height: spaceRow.height

                        Rectangle { anchors.fill: parent; color: Qt.alpha(Theme.text, wsMouse.containsMouse ? 0.18 : 0) }
                        MonoIcon {
                            id: wsIcon
                            visible: ws.app !== undefined
                            anchors.centerIn: parent
                            anchors.horizontalCenterOffset: -4    // room for the number
                            size: 16
                            opacity: ws.active ? 1 : 0.65
                            name: ws.entry ? ws.entry.icon : (ws.app ? ws.app.name.toLowerCase() : "")
                        }
                        // on the icon's bottom right corner, plain: nothing to act on, unlike a Badge
                        Text {
                            x: ws.app !== undefined ? wsIcon.x + wsIcon.width : (parent.width - width) / 2
                            y: ws.app !== undefined ? wsIcon.y + wsIcon.height - height + 5 : (parent.height - height) / 2
                            text: ws.wsId
                            color: ws.active ? Theme.bright : ws.app !== undefined ? Theme.text : Theme.dim
                            font.family: Theme.barFont
                            font.pixelSize: ws.app !== undefined ? Theme.fontSmall + 1 : Theme.fontSize
                            font.weight: ws.app !== undefined ? Font.DemiBold : Font.Normal
                        }
                        MouseArea {
                            id: wsMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            onClicked: Quickshell.execDetached(["hyprctl", "eval", "goto_workspace(" + ws.wsId + ")"])
                        }
                    }
                }
            }
            Rectangle {
                id: line
                property bool placed: false     // no slide in from the left when the bar appears
                visible: spaces.at >= 0
                anchors.bottom: parent.bottom
                x: Math.max(0, spaces.at) * spaces.cell
                width: spaces.cell
                height: 3
                color: Theme.accent
                Behavior on x { enabled: line.placed; NumberAnimation { duration: Theme.moveMs; easing.type: Easing.OutCubic } }
                Timer { interval: 500; running: true; onTriggered: line.placed = true }
            }
        }

        // right, left to right: Top 2000, progress, volume, Bluetooth, Wi-Fi, battery;
        // the stats are on the desktop (DesktopStats.qml)
        RowLayout {
            id: status
            anchors { right: parent.right; top: parent.top; bottom: parent.bottom; rightMargin: Theme.s }
            spacing: 0

            // NPO Radio 2 Top 2000: song on air and its number; click opens its panel
            BarItem {
                name: "top2000"
                visible: Top2000State.season || Top2000State.playing   // still there to stop it after midnight
                Layout.fillHeight: true
                inRow: true
                padding: 0
                onClicked: {
                    Top2000State.anchorX = mapToItem(null, width / 2, 0).x
                    Top2000State.open = !Top2000State.open
                }
                Rectangle {
                    // the whole item, edge to edge
                    implicitWidth: Math.max(36, top2000Text.implicitWidth + 2 * Theme.m)
                    implicitHeight: bar.height
                    // listening: filled NPO Radio 2 red; otherwise just the red outline
                    color: Top2000State.playing ? "#e6001e" : "transparent"
                    border.color: "#e6001e"
                    border.width: 2
                    Text {
                        id: top2000Text
                        anchors.centerIn: parent
                        text: Top2000State.number !== "" ? "#" + Top2000State.number : "Top 2000"
                        color: Theme.bright
                        font.family: Theme.barFont
                        font.pixelSize: Theme.fontSize
                        font.weight: Font.DemiBold
                    }
                }
            }

            // running tasks (hypr-progress): count and overall percent, green or red for a moment when one ends
            BarItem {
                id: progressItem
                name: "progress"
                visible: ProgressState.tasks.length > 0
                Layout.fillHeight: true
                inRow: true
                lit: ProgressState.panelOpen
                onClicked: ProgressState.panelOpen = !ProgressState.panelOpen
                readonly property color tone: ProgressState.flash === "done" ? Theme.live : ProgressState.flash !== "" ? Theme.bad
                    : ProgressState.activeCount > 0 ? Theme.bright : Theme.dim
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    path: ProgressState.flash === "done" ? Icons.check : ProgressState.flash !== "" ? Icons.close : Icons.download
                    size: 17
                    color: progressItem.tone
                }
                Text {
                    visible: ProgressState.activeCount > 0
                    anchors.verticalCenter: parent.verticalCenter
                    text: (ProgressState.activeCount > 1 ? ProgressState.activeCount + "  " : "") + (ProgressState.overallPct >= 0 ? Math.floor(ProgressState.overallPct) + "%" : "")
                    color: progressItem.tone
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    font.features: { "tnum": 1 }
                }
            }

            // volume: click the audio panel, middle click mutes, wheel changes it
            BarItem {
                id: volItem
                name: "audio"
                Layout.fillHeight: true
                inRow: true
                lit: AudioState.panelOpen
                readonly property var audio: bar.sink ? bar.sink.audio : null
                readonly property bool muted: !audio || audio.muted
                onClicked: mouse => {
                    if (mouse.button === Qt.MiddleButton) { if (audio) audio.muted = !audio.muted }
                    else if (mouse.button === Qt.LeftButton) AudioState.panelOpen = !AudioState.panelOpen
                }
                onWheel: w => {
                    if (!audio || w.angleDelta.y === 0) return
                    const v = audio.volume
                    let next = v + (w.angleDelta.y > 0 ? 0.05 : -0.05)
                    if ((v < 0.995 && next > 1) || (v > 1.005 && next < 1)) next = 1    // stop at 100% on the way
                    audio.volume = Math.max(0, Math.min(Theme.volumeMax, next))
                }
                Icon {
                    anchors.verticalCenter: parent.verticalCenter
                    path: Icons.volume(volItem.audio ? volItem.audio.volume : 0, volItem.muted)
                    size: 17
                    color: Theme.bright
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: volItem.muted ? "mute" : Math.round(volItem.audio.volume * 100) + "%"
                    color: Theme.bright
                    font.family: Theme.barFont
                    font.pixelSize: Theme.fontSize
                    font.features: { "tnum": 1 }
                }
            }

            // bluetooth: orange while connecting, bright with a device, dim and struck through when off
            BarItem {
                id: btItem
                name: "bt"
                readonly property var adapter: Bluetooth.defaultAdapter
                readonly property bool on: adapter !== null && adapter.enabled
                readonly property bool linked: on && adapter.devices.values.some(d => d.connected)
                readonly property bool busy: on && adapter.devices.values.some(d => d.state === BluetoothDeviceState.Connecting)
                visible: adapter !== null
                Layout.fillHeight: true
                inRow: true
                lit: BluetoothState.panelOpen
                onClicked: BluetoothState.panelOpen = !BluetoothState.panelOpen
                Item {
                    implicitWidth: 16
                    implicitHeight: 16
                    Icon { path: Icons.bluetooth; size: 16; color: btItem.busy ? Theme.change : btItem.linked ? Theme.bright : btItem.on ? Theme.text : Theme.dim }
                    Rectangle { visible: !btItem.on; anchors.centerIn: parent; width: 2; height: 20; rotation: 45; color: Theme.dim }
                }
            }

            // the network panel: wifi signal, with T (tailscale) and M (mullvad) at the bottom, either side of where the arcs meet, while up
            BarItem {
                name: "net"
                Layout.fillHeight: true
                inRow: true
                minWidth: 40
                padding: 0
                lit: Net.panelOpen
                onClicked: Net.panelOpen = !Net.panelOpen
                Item {
                    implicitWidth: 40
                    implicitHeight: 18
                    Icon {
                        anchors.centerIn: parent
                        path: !Net.wifiOn || Net.wifiSsid === "" ? Icons.wifiOff : Net.wifiSignal < 0.4 ? Icons.wifiWeak : Icons.wifi
                        size: 18
                        stroke: 2.4
                        color: Net.wifiSsid !== "" ? Theme.bright : Theme.dim
                    }
                    Repeater {
                        model: (Net.tailscaleUp ? ["T"] : []).concat(Net.mullvadUp ? ["M"] : [])
                        delegate: Text {
                            required property string modelData
                            x: modelData === "T" ? parent.width / 2 - 4 - width : parent.width / 2 + 4
                            anchors.bottom: parent.bottom
                            anchors.bottomMargin: -3
                            width: 11
                            horizontalAlignment: Text.AlignHCenter
                            text: modelData
                            color: Theme.live
                            font.family: Theme.barFont
                            font.pixelSize: 7
                            font.weight: Font.DemiBold
                        }
                    }
                }
            }

            // battery: its card has the percent, the time left and the power modes
            BarItem {
                id: batItem
                name: "battery"
                readonly property var bat: UPower.displayDevice
                readonly property bool charging: bat !== null && bat.state === UPowerDeviceState.Charging
                readonly property real level: bat ? Math.max(0, Math.min(1, bat.percentage)) : 0
                readonly property color tone: !charging && level < 0.15 ? Theme.bad : Theme.bright
                visible: bat !== null && bat.isPresent
                Layout.fillHeight: true
                inRow: true
                minWidth: 40
                lit: BatteryState.panelOpen
                onClicked: BatteryState.panelOpen = !BatteryState.panelOpen
                Item {
                    implicitWidth: 23
                    implicitHeight: 14
                    Rectangle { y: 1; width: 20; height: 12; color: "transparent"; border.width: 2; border.color: batItem.tone }
                    Rectangle { x: 21; y: 4; width: 2; height: 6; color: batItem.tone }
                    Rectangle {
                        visible: !batItem.charging
                        x: 3; y: 4; height: 6
                        width: Math.max(1, Math.round(14 * batItem.level))
                        color: batItem.tone
                    }
                    Icon {
                        visible: batItem.charging
                        x: 4; y: 1; size: 12
                        filled: true
                        path: "M14 1L4 14h7l-1 9 10-13h-7z"
                        color: batItem.tone
                    }
                }
            }
        }
    }
}
