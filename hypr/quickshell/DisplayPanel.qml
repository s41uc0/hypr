import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Display panel under the bar (bar icon, only there while several screens are attached, or SUPER+D):
// per screen on/off, resolution and refresh rate, scale, mirror and left to right order,
// and presets for all of them. Changes last until the next config reload.
Scope {
    id: root

    IpcHandler {
        target: "display"
        function toggle(): void { CastState.tab = "displays"; DisplayState.panelOpen = !DisplayState.panelOpen }
        // the same things the panel's buttons do, for scripts and for testing them
        function extend(): void { DisplayState.extendAll() }
        function mirrorAll(): void { DisplayState.mirrorAll() }
        function only(name: string): void { DisplayState.only(name) }
        function power(name: string): void { DisplayState.toggle(name) }
        function mirror(name: string): void { DisplayState.toggleMirror(name) }
        function primary(name: string): void { DisplayState.setPrimary(name) }
        function assign(n: int): void { DisplayState.assign(n) }
        function resetAssignments(): void { DisplayState.resetAssignments() }
        function state(): string {
            return DisplayState.monitors.map(m => m.name + " " + (m.disabled ? "off" : m.mode + " " + m.x + "," + m.y + " x" + m.scale
                + (m.mirror ? " mirror of " + m.mirror : "") + (m.name === DisplayState.primaryName ? " primary" : ""))).join("\n")
        }
    }

    HyprlandFocusGrab {
        windows: [win]
        active: DisplayState.panelOpen
        onCleared: DisplayState.panelOpen = false
    }

    // while the panel is open every screen says which one it is, bottom right: the name the panel and
    // the map use, and below it what the monitor calls itself (make, model, serial)
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: tag
            required property var modelData
            screen: modelData
            visible: DisplayState.panelOpen
            anchors { bottom: true; right: true }
            margins { bottom: 24; right: 24 }
            implicitWidth: tagText.implicitWidth + 32
            implicitHeight: tagText.implicitHeight + 24
            color: "transparent"
            exclusionMode: ExclusionMode.Ignore
            // clicks go through to whatever is below
            mask: Region {}
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "hypr-display-id"

            Rectangle {
                anchors.fill: parent
                color: Theme.bg
                border.color: Theme.accent
                border.width: 2

                Column {
                    id: tagText
                    anchors.centerIn: parent
                    spacing: 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: tag.modelData.name
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: 30
                        font.bold: true
                    }
                    Text {
                        visible: tag.modelData.name === DisplayState.primaryName
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: "★ primary"
                        color: Theme.accent
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        readonly property var mon: DisplayState.find(tag.modelData.name)
                        text: mon ? mon.desc : ""
                        color: Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                }
            }
        }
    }

    PanelWindow {
        id: win
        visible: DisplayState.panelOpen
        anchors { top: true; left: BarAnchor.has("display"); right: !BarAnchor.has("display") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("display", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 500
        implicitHeight: Math.min(640, (CastState.tab === "cast" ? castSection.implicitHeight : col.implicitHeight) + 24 + 30)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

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
            property bool enabled: true
            signal clicked
            implicitWidth: Math.max(24, t.implicitWidth + 14)
            implicitHeight: 24
            opacity: enabled ? 1 : 0.35
            color: lit ? Theme.accent : (m.containsMouse && enabled ? Theme.line : Theme.bgAlt)
            Label { id: t; anchors.centerIn: parent; color: btn.lit ? Theme.bg : Theme.text }
            MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; onClicked: if (btn.enabled) btn.clicked() }
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            FocusScope {
                anchors.fill: parent
                focus: true
                Keys.onEscapePressed: DisplayState.panelOpen = false

                // the two parts of this panel
                Row {
                    id: tabs
                    anchors { left: parent.left; top: parent.top; leftMargin: 12; topMargin: 10 }
                    spacing: 6
                    Repeater {
                        model: [["displays", "Displays"], ["cast", "Cast"]]
                        delegate: Btn {
                            required property var modelData
                            text: modelData[1]
                            lit: CastState.tab === modelData[0]
                            implicitHeight: 24
                            onClicked: CastState.tab = modelData[0]
                        }
                    }
                }

                CastSection {
                    id: castSection
                    visible: CastState.tab === "cast"
                    anchors { left: parent.left; right: parent.right; top: tabs.bottom; margins: 12; topMargin: 10 }
                }

                Flickable {
                    visible: CastState.tab === "displays"
                    anchors { left: parent.left; right: parent.right; top: tabs.bottom; bottom: parent.bottom; margins: 12; topMargin: 10 }
                    contentHeight: col.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: col
                        width: parent.width
                        spacing: 6

                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Label { text: "Displays"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                            Btn { text: "extend"; onClicked: DisplayState.extendAll() }
                            Btn { text: "mirror"; onClicked: DisplayState.mirrorAll() }
                        }

                        // the screens as they sit next to each other: drag one to move it, like in windows;
                        // it snaps against the others
                        Rectangle {
                            id: map
                            // only when there is something to arrange: two screens or more in use
                            visible: screens.length >= 2
                            Layout.fillWidth: true
                            implicitHeight: 150
                            color: Theme.bgAlt
                            clip: true

                            readonly property var screens: DisplayState.placed
                            // the names of the tiles: replaced only when a screen is added or removed, so a refresh
                            // of the positions does not rebuild the tiles (and drop a drag in progress)
                            property var names: []
                            // a tile is being dragged: the map keeps its scale and offset until it is dropped
                            property bool busy: false
                            property real sc: 1
                            property real ox: 0
                            property real oy: 0

                            // fits the screens in the map, with room to drag one out beyond the others on every side
                            function fit() {
                                const s = screens
                                if (s.length === 0) return
                                const lw = DisplayState.logicalWidth, lh = DisplayState.logicalHeight
                                const x0 = Math.min(...s.map(m => m.x)), y0 = Math.min(...s.map(m => m.y))
                                const x1 = Math.max(...s.map(m => m.x + lw(m))), y1 = Math.max(...s.map(m => m.y + lh(m)))
                                const bigW = Math.max(...s.map(m => lw(m))), bigH = Math.max(...s.map(m => lh(m)))
                                sc = Math.min((width - 16) / (x1 - x0 + 1.2 * bigW), (height - 16) / (y1 - y0 + 1.2 * bigH))
                                ox = (width - (x1 - x0) * sc) / 2 - x0 * sc
                                oy = (height - (y1 - y0) * sc) / 2 - y0 * sc
                            }
                            onScreensChanged: {
                                const n = screens.map(m => m.name)
                                if (n.join() !== names.join()) names = n
                                if (!busy) fit()
                            }
                            onWidthChanged: if (!busy) fit()
                            Component.onCompleted: fit()

                            Repeater {
                                model: map.names
                                delegate: Rectangle {
                                    id: tile
                                    required property string modelData
                                    readonly property var mon: DisplayState.find(modelData)
                                    property real dx: 0
                                    property real dy: 0
                                    property bool dragging: false
                                    // where it lands when dropped now
                                    property var snap: ({ x: 0, y: 0 })
                                    visible: mon !== undefined
                                    x: map.ox + (mon ? mon.x : 0) * map.sc + dx
                                    y: map.oy + (mon ? mon.y : 0) * map.sc + dy
                                    width: (mon ? DisplayState.logicalWidth(mon) : 0) * map.sc
                                    height: (mon ? DisplayState.logicalHeight(mon) : 0) * map.sc
                                    color: dragging ? Theme.accent : Theme.line
                                    border.color: dragging ? Theme.bright : Theme.dim
                                    border.width: 1
                                    z: dragging ? 1 : 0

                                    // the place it will snap to
                                    Rectangle {
                                        visible: tile.dragging
                                        x: map.ox + tile.snap.x * map.sc - tile.x
                                        y: map.oy + tile.snap.y * map.sc - tile.y
                                        width: tile.width
                                        height: tile.height
                                        z: -1
                                        color: "transparent"
                                        border.color: Theme.accent
                                        border.width: 2
                                    }
                                    Label {
                                        anchors { fill: parent; margins: 3 }
                                        text: tile.modelData + (tile.modelData === DisplayState.primaryName ? " ★" : "")
                                        color: tile.dragging ? Theme.bg : Theme.text
                                        font.pixelSize: Theme.fontSize - 2
                                        horizontalAlignment: Text.AlignHCenter
                                        verticalAlignment: Text.AlignVCenter
                                        wrapMode: Text.NoWrap
                                    }
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.SizeAllCursor
                                        property real sx: 0
                                        property real sy: 0
                                        // the pointer in the map, which stands still (in the tile it moves with the tile)
                                        function inMap(m) { return mapToItem(map, m.x, m.y) }
                                        onPressed: m => {
                                            const p = inMap(m)
                                            sx = p.x; sy = p.y
                                            map.busy = true
                                            tile.dragging = true
                                            tile.snap = { x: tile.mon.x, y: tile.mon.y }
                                        }
                                        onPositionChanged: m => {
                                            if (!pressed) return
                                            const p = inMap(m)
                                            tile.dx = p.x - sx
                                            tile.dy = p.y - sy
                                            tile.snap = DisplayState.snapTo(tile.modelData, tile.mon.x + tile.dx / map.sc, tile.mon.y + tile.dy / map.sc)
                                        }
                                        onReleased: {
                                            const moved = Math.abs(tile.dx) + Math.abs(tile.dy) > 3
                                            const name = tile.modelData
                                            const nx = tile.mon.x + tile.dx / map.sc, ny = tile.mon.y + tile.dy / map.sc
                                            tile.dx = 0; tile.dy = 0
                                            tile.dragging = false
                                            map.busy = false
                                            if (moved) DisplayState.drop(name, nx, ny)
                                            else map.fit()
                                        }
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: DisplayState.monitors
                            delegate: Rectangle {
                                id: card
                                required property var modelData
                                required property int index
                                readonly property bool off: modelData.disabled
                                Layout.fillWidth: true
                                implicitHeight: cc.implicitHeight + 16
                                color: Theme.bgAlt
                                opacity: off ? 0.7 : 1

                                ColumnLayout {
                                    id: cc
                                    anchors { fill: parent; margins: 8 }
                                    spacing: 6

                                    RowLayout {
                                        Layout.fillWidth: true
                                        spacing: 8
                                        Label {
                                            text: card.modelData.name + (card.modelData.name === DisplayState.primaryName ? " ★" : "")
                                            color: card.off ? Theme.dim : Theme.bright
                                            font.bold: true
                                        }
                                        Label {
                                            text: card.modelData.desc
                                            color: Theme.dim
                                            font.pixelSize: Theme.fontSize - 2
                                            Layout.fillWidth: true
                                        }
                                        Btn {
                                            visible: !card.off
                                            text: "primary"
                                            lit: card.modelData.name === DisplayState.primaryName
                                            onClicked: DisplayState.setPrimary(card.modelData.name)
                                        }
                                        Btn {
                                            text: card.off ? "off" : "on"
                                            lit: !card.off
                                            enabled: card.off || DisplayState.enabledCount > 1
                                            onClicked: DisplayState.toggle(card.modelData.name)
                                        }
                                    }

                                    RowLayout {
                                        visible: !card.off
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Label { text: "mode"; color: Theme.dim; Layout.preferredWidth: 44 }
                                        Btn { text: "‹"; onClicked: DisplayState.cycleMode(card.modelData.name, -1) }
                                        Label {
                                            text: card.modelData.mode.replace(/\.00$/, "").replace(/(\.\d)0$/, "$1") + " Hz"
                                            horizontalAlignment: Text.AlignHCenter
                                            Layout.fillWidth: true
                                        }
                                        Btn { text: "›"; onClicked: DisplayState.cycleMode(card.modelData.name, 1) }
                                    }

                                    RowLayout {
                                        visible: !card.off
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Label { text: "scale"; color: Theme.dim; Layout.preferredWidth: 44 }
                                        Btn { text: "−"; onClicked: DisplayState.setScale(card.modelData.name, card.modelData.scale - 0.25) }
                                        Label {
                                            text: card.modelData.scale
                                            horizontalAlignment: Text.AlignHCenter
                                            Layout.fillWidth: true
                                        }
                                        Btn { text: "+"; onClicked: DisplayState.setScale(card.modelData.name, card.modelData.scale + 0.25) }
                                    }

                                    RowLayout {
                                        visible: !card.off
                                        Layout.fillWidth: true
                                        spacing: 4
                                        Label { text: "place"; color: Theme.dim; Layout.preferredWidth: 44 }
                                        Btn { text: "◀"; enabled: card.index > 0; onClicked: DisplayState.move(card.modelData.name, -1) }
                                        Btn { text: "▶"; enabled: card.index < DisplayState.monitors.length - 1; onClicked: DisplayState.move(card.modelData.name, 1) }
                                        Item { Layout.fillWidth: true }
                                        Btn {
                                            text: "rotate" + (card.modelData.transform ? " " + card.modelData.transform * 90 + "°" : "")
                                            lit: card.modelData.transform !== 0
                                            onClicked: DisplayState.rotate(card.modelData.name)
                                        }
                                        Btn {
                                            text: "mirror"
                                            lit: card.modelData.mirror !== ""
                                            onClicked: DisplayState.toggleMirror(card.modelData.name)
                                        }
                                        Btn { text: "only"; onClicked: DisplayState.only(card.modelData.name) }
                                    }
                                }
                            }
                        }

                        RowLayout {
                            visible: Object.keys(DisplayState.wsOverrides).length > 0
                            Layout.fillWidth: true
                            Label {
                                text: "forced here: workspace " + Object.keys(DisplayState.wsOverrides).sort((a, b) => a - b).join(", ")
                                color: Theme.dim
                                font.pixelSize: Theme.fontSize - 2
                                Layout.fillWidth: true
                            }
                            Btn { text: "reset"; onClicked: DisplayState.resetAssignments() }
                        }
                        Label {
                            text: "CTRL+SUPER+1..0 forces a workspace onto the focused screen"
                            color: Theme.dim
                            font.pixelSize: Theme.fontSize - 2
                        }
                        Label {
                            text: "remembered for this set of screens"
                            color: Theme.dim
                            font.pixelSize: Theme.fontSize - 2
                        }
                    }
                }
            }
        }
    }
}
