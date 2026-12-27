import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Display panel under the bar (SUPER+D, or the bar icon with several screens): per screen resolution
// and refresh rate, scale and rotation; with several screens also on/off, primary, mirror, left to right
// order and presets for all of them. Casting has its own panel (CastPanel.qml).
Scope {
    id: root

    IpcHandler {
        target: "display"
        function toggle(): void { if (DisplayState.panelOpen) DisplayState.panelOpen = false; else CastState.show("displays") }
        // the same things the panel's buttons do, for scripts and for testing them
        function extend(): void { DisplayState.extendAll() }
        function mirrorAll(): void { DisplayState.mirrorAll() }
        function only(name: string): void { DisplayState.only(name) }
        function power(name: string): void { DisplayState.toggle(name) }
        function mirror(name: string): void { DisplayState.toggleMirror(name) }
        function primary(name: string): void { DisplayState.setPrimary(name) }
        function assign(n: int): void { DisplayState.assign(n) }
        function resetAssignments(): void { DisplayState.resetAssignments() }
        function keep(): void { DisplayState.keep() }
        function revert(): void { DisplayState.revert() }
        function state(): string {
            return DisplayState.monitors.map(m => m.name + " " + (m.disabled ? "off" : m.mode + " " + m.x + "," + m.y + " x" + m.scale
                + (m.mirror ? " mirror of " + m.mirror : "") + (m.name === DisplayState.primaryName ? " primary" : ""))).join("\n")
        }
    }

    // "Keep it" / "Revert" on every screen while a change is on trial
    DisplayConfirm {}

    // while the panel is open each of several screens says which one it is, bottom right: the name the panel and
    // the map use, and below it what the monitor calls itself (make, model, serial)
    Variants {
        model: Quickshell.screens

        PanelWindow {
            id: tag
            required property var modelData
            screen: modelData
            visible: DisplayState.panelOpen && DisplayState.multi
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

    Panel {
        id: win
        anchorName: "display"
        open: DisplayState.panelOpen
        onDismissed: DisplayState.panelOpen = false
        onOpened: if (DisplayState.unkept) keepButton.forceActiveFocus(); else tabs.focusLit()
        implicitWidth: 500
        implicitHeight: Math.min(640, col.implicitHeight + 2 * padding)

        // a new trial puts the keyboard on "Keep it"; further changes leave it where it is
        Connections {
            target: DisplayState
            function onUnkeptChanged() {
                if (!win.open) return
                if (DisplayState.unkept) Qt.callLater(() => keepButton.forceActiveFocus())
                else Qt.callLater(win.takeFocus)
            }
        }

        Flickable {
            // Escape takes an unkept change back before it closes the panel
            Keys.onEscapePressed: e => { if (DisplayState.unkept) DisplayState.revert(); else e.accepted = false }
            anchors.fill: parent
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 6
                    CastSection.Tabs { id: tabs; current: "displays" }
                    PanelLabel { visible: !DisplayState.multi; text: "Displays"; color: Theme.accent; font.bold: true }
                    Item { Layout.fillWidth: true }
                    PanelButton { visible: DisplayState.multi; text: "extend"; onClicked: DisplayState.extendAll() }
                    PanelButton { visible: DisplayState.multi; text: "mirror"; onClicked: DisplayState.mirrorAll() }
                }

                RowLayout {
                    visible: DisplayState.unkept
                    Layout.fillWidth: true
                    spacing: 6
                    PanelButton { id: keepButton; text: "Keep it"; Layout.fillWidth: true; Layout.preferredWidth: 1; onClicked: DisplayState.keep() }
                    PanelButton { text: "Revert · " + DisplayState.secondsLeft + " s"; Layout.fillWidth: true; Layout.preferredWidth: 1; onClicked: DisplayState.revert() }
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
                        PanelLabel {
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

                // by index, so a change keeps the cards (and the keyboard focus)
                Repeater {
                    model: DisplayState.monitors.length
                    delegate: Rectangle {
                        id: card
                        required property int index
                        readonly property var modelData: DisplayState.monitors[index] || ({ name: "", desc: "", mode: "", scale: 1, transform: 0, disabled: false, mirror: "" })
                        readonly property bool off: modelData.disabled
                        Layout.fillWidth: true
                        implicitHeight: cc.implicitHeight + 16
                        color: Theme.card
                        opacity: off ? 0.7 : 1

                        ColumnLayout {
                            id: cc
                            anchors { fill: parent; margins: 8 }
                            spacing: 6

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                PanelLabel {
                                    text: card.modelData.name + (DisplayState.multi && card.modelData.name === DisplayState.primaryName ? " ★" : "")
                                    color: card.off ? Theme.dim : Theme.bright
                                    font.bold: true
                                }
                                PanelLabel {
                                    text: card.modelData.desc
                                    color: Theme.dim
                                    font.pixelSize: Theme.fontSize - 2
                                    Layout.fillWidth: true
                                }
                                PanelButton {
                                    visible: DisplayState.multi && !card.off
                                    text: "primary"
                                    lit: card.modelData.name === DisplayState.primaryName
                                    onClicked: DisplayState.setPrimary(card.modelData.name)
                                }
                                PanelButton {
                                    visible: DisplayState.multi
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
                                PanelLabel { text: "mode"; color: Theme.dim; Layout.preferredWidth: 44 }
                                PanelButton { text: "‹"; onClicked: DisplayState.cycleMode(card.modelData.name, -1) }
                                PanelLabel {
                                    text: card.modelData.mode.replace(/\.00$/, "").replace(/(\.\d)0$/, "$1") + " Hz"
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                }
                                PanelButton { text: "›"; onClicked: DisplayState.cycleMode(card.modelData.name, 1) }
                            }

                            RowLayout {
                                visible: !card.off
                                Layout.fillWidth: true
                                spacing: 4
                                PanelLabel { text: "scale"; color: Theme.dim; Layout.preferredWidth: 44 }
                                PanelButton { text: "−"; onClicked: DisplayState.setScale(card.modelData.name, card.modelData.scale - 0.25) }
                                PanelLabel {
                                    text: card.modelData.scale
                                    horizontalAlignment: Text.AlignHCenter
                                    Layout.fillWidth: true
                                }
                                PanelButton { text: "+"; onClicked: DisplayState.setScale(card.modelData.name, card.modelData.scale + 0.25) }
                            }

                            RowLayout {
                                visible: !card.off
                                Layout.fillWidth: true
                                spacing: 4
                                PanelLabel { text: DisplayState.multi ? "place" : "turn"; color: Theme.dim; Layout.preferredWidth: 44 }
                                PanelButton { visible: DisplayState.multi; text: "◀"; enabled: card.index > 0; onClicked: DisplayState.move(card.modelData.name, -1) }
                                PanelButton { visible: DisplayState.multi; text: "▶"; enabled: card.index < DisplayState.monitors.length - 1; onClicked: DisplayState.move(card.modelData.name, 1) }
                                Item { visible: DisplayState.multi; Layout.fillWidth: true }
                                PanelButton {
                                    text: "rotate" + (card.modelData.transform ? " " + card.modelData.transform * 90 + "°" : "")
                                    lit: card.modelData.transform !== 0
                                    onClicked: DisplayState.rotate(card.modelData.name)
                                }
                                PanelButton {
                                    visible: card.modelData.mirror !== "" || DisplayState.enabledCount > 1
                                    text: "mirror"
                                    lit: card.modelData.mirror !== ""
                                    onClicked: DisplayState.toggleMirror(card.modelData.name)
                                }
                                PanelButton { visible: DisplayState.enabledCount > 1; text: "only"; onClicked: DisplayState.only(card.modelData.name) }
                                Item { visible: !DisplayState.multi; Layout.fillWidth: true }
                            }
                        }
                    }
                }

                RowLayout {
                    visible: DisplayState.multi && Object.keys(DisplayState.wsOverrides).length > 0
                    Layout.fillWidth: true
                    PanelLabel {
                        text: "forced here: workspace " + Object.keys(DisplayState.wsOverrides).sort((a, b) => a - b).join(", ")
                        color: Theme.dim
                        font.pixelSize: Theme.fontSize - 2
                        Layout.fillWidth: true
                    }
                    PanelButton { text: "reset"; onClicked: DisplayState.resetAssignments() }
                }
            }
        }
    }
}
