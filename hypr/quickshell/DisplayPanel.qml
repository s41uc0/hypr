import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "controls"

// Display panel under the bar (SUPER+D, or the bar icon with several screens): per screen resolution
// and refresh rate, scale and rotation; with several screens also on/off, primary, mirror, a map to
// arrange them and presets for all of them; a virtual screen can be removed. Casting has its own panel (CastPanel.qml).
Scope {
    id: root

    IpcHandler {
        target: "display"
        function toggle(): void { DisplayState.panelOpen = !DisplayState.panelOpen }
        // the same things the panel's buttons do, for scripts and for testing them
        function extend(): void { DisplayState.extendAll() }
        function mirrorAll(): void { DisplayState.mirrorAll() }
        function only(name: string): void { DisplayState.only(name) }
        function power(name: string): void { DisplayState.toggle(name) }
        function remove(name: string): void { DisplayState.remove(name) }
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

    // "2560 × 1440 · 144 Hz"
    function modeText(mode) {
        const p = mode.split("@")
        return p[0].replace("x", " × ") + (p[1] ? " · " + p[1].replace(/\.00$/, "").replace(/(\.\d)0$/, "$1") + " Hz" : "")
    }

    Panel {
        id: win
        anchorName: "display"
        open: DisplayState.panelOpen
        onDismissed: DisplayState.panelOpen = false
        onOpened: if (DisplayState.unkept) keepButton.forceActiveFocus(); else if (presets.visible) presets.focusCurrent()
        padding: Theme.m
        implicitWidth: 410
        implicitHeight: Math.min((screen ? screen.height : 800) - Theme.barHeight - 16, col.implicitHeight + 2 * padding)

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
            id: flick
            // Escape takes an unkept change back before it closes the panel
            Keys.onEscapePressed: e => { if (DisplayState.unkept) DisplayState.revert(); else e.accepted = false }
            anchors.fill: parent
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: Theme.m

                // the screens as they sit next to each other: drag one to move it, like in windows (or use the
                // arrow keys on it); it snaps against the others
                Rectangle {
                    id: map
                    // only when there is something to arrange: two screens or more in use
                    visible: screens.length >= 2
                    Layout.fillWidth: true
                    implicitHeight: 170
                    color: Theme.well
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
                            color: dragging || drag.containsMouse ? Theme.raisedHover : Theme.raised
                            border.color: Theme.accent
                            border.width: dragging ? 2 : 1
                            z: dragging ? 1 : 0
                            activeFocusOnTab: true
                            Keys.onPressed: e => {
                                const d = e.key === Qt.Key_Left ? [-1, 0] : e.key === Qt.Key_Right ? [1, 0]
                                    : e.key === Qt.Key_Up ? [0, -1] : e.key === Qt.Key_Down ? [0, 1] : null
                                if (!d) return
                                DisplayState.nudge(tile.modelData, d[0], d[1])
                                e.accepted = true
                            }

                            // the place it will snap to
                            Rectangle {
                                visible: tile.dragging
                                x: map.ox + tile.snap.x * map.sc - tile.x
                                y: map.oy + tile.snap.y * map.sc - tile.y
                                width: tile.width
                                height: tile.height
                                z: -1
                                color: "transparent"
                                border.color: Theme.change
                                border.width: 2
                            }
                            PanelLabel {
                                anchors { fill: parent; margins: Theme.xs }
                                text: tile.modelData + (tile.modelData === DisplayState.primaryName ? " ★" : "")
                                color: Theme.bright
                                horizontalAlignment: Text.AlignHCenter
                                verticalAlignment: Text.AlignVCenter
                            }
                            FocusRing {}
                            MouseArea {
                                id: drag
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.SizeAllCursor
                                preventStealing: true
                                property real sx: 0
                                property real sy: 0
                                // the pointer in the map, which stands still (in the tile it moves with the tile)
                                function inMap(m) { return mapToItem(map, m.x, m.y) }
                                onPressed: m => {
                                    const p = inMap(m)
                                    tile.forceActiveFocus()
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

                // a change on trial: it goes back by itself unless it is kept
                Rectangle {
                    visible: DisplayState.unkept
                    Layout.fillWidth: true
                    implicitHeight: Theme.control + 2 * Theme.m
                    color: Theme.bgAlt
                    Rectangle { width: parent.width; height: 3; color: Theme.change }
                    RowLayout {
                        anchors { fill: parent; margins: Theme.m }
                        spacing: Theme.s
                        PanelLabel { Layout.fillWidth: true; text: "Going back in " + DisplayState.secondsLeft + " s" }
                        Btn { text: "Go back"; onClicked: DisplayState.revert() }
                        Btn { id: keepButton; text: "Keep it"; lit: true; onClicked: DisplayState.keep() }
                    }
                }

                // all screens at once: side by side, all the same, or only one of them
                Segmented {
                    id: presets
                    visible: DisplayState.multi
                    Layout.fillWidth: true
                    fill: true
                    model: [{ id: "extend", text: "Extend" }, { id: "mirror", text: "Mirror" }]
                        .concat(DisplayState.monitors.map(m => ({ id: "only:" + m.name, text: m.name })))
                    current: {
                        const on = DisplayState.monitors.filter(m => !m.disabled)
                        if (on.length === 1) return "only:" + on[0].name
                        if (on.length !== DisplayState.monitors.length) return ""
                        const copies = on.filter(m => m.mirror).length
                        return copies === 0 ? "extend" : copies === on.length - 1 ? "mirror" : ""
                    }
                    onPicked: id => {
                        if (id === "extend") DisplayState.extendAll()
                        else if (id === "mirror") DisplayState.mirrorAll()
                        else DisplayState.only(id.slice(5))
                    }
                }

                // by index, so a change keeps the cards (and the keyboard focus)
                Repeater {
                    model: DisplayState.monitors.length
                    delegate: Rectangle {
                        id: card
                        required property int index
                        readonly property var mon: DisplayState.monitors[index] || ({ name: "", desc: "", mode: "", modes: [], scale: 1, transform: 0, disabled: false, mirror: "" })
                        readonly property bool off: mon.disabled
                        Layout.fillWidth: true
                        implicitHeight: cc.implicitHeight + 2 * Theme.m
                        color: Theme.bgAlt

                        ColumnLayout {
                            id: cc
                            anchors { fill: parent; margins: Theme.m }
                            spacing: Theme.s

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.m
                                PanelLabel {
                                    text: card.mon.name
                                    color: card.off ? Theme.dim : Theme.bright
                                    font.bold: true
                                }
                                PanelLabel { Layout.fillWidth: true; text: card.mon.desc; color: Theme.dim }
                                DangerButton {
                                    visible: card.mon.headless === true && DisplayState.removable(card.mon.name)
                                    onConfirmed: {
                                        DisplayState.remove(card.mon.name)
                                        win.takeFocus()   // this button goes with its screen
                                    }
                                }
                                Switch {
                                    visible: DisplayState.multi
                                    checked: !card.off
                                    enabled: card.off || DisplayState.enabledCount > 1
                                    onToggled: DisplayState.toggle(card.mon.name)
                                }
                            }

                            RowLayout {
                                visible: !card.off
                                Layout.fillWidth: true
                                spacing: Theme.s
                                Dropdown {
                                    Layout.fillWidth: true
                                    items: card.mon.modes.filter((m, i, all) => all.indexOf(m) === i).map(m => ({ id: m, text: root.modeText(m) }))
                                    current: card.mon.mode
                                    label: root.modeText(card.mon.mode)
                                    onPicked: id => { if (id !== card.mon.mode) DisplayState.setMode(card.mon.name, id) }
                                }
                                NumberField {
                                    value: Math.round(card.mon.scale * 100)
                                    from: 50
                                    to: 300
                                    step: 25
                                    suffix: "%"
                                    onCommitted: v => DisplayState.setScale(card.mon.name, v / 100)
                                }
                            }

                            RowLayout {
                                visible: !card.off
                                Layout.fillWidth: true
                                spacing: Theme.s
                                Btn {
                                    visible: DisplayState.multi
                                    text: "Main screen"
                                    lit: card.mon.name === DisplayState.primaryName
                                    onClicked: DisplayState.setPrimary(card.mon.name)
                                }
                                Item { Layout.fillWidth: true }
                                Btn {
                                    visible: card.mon.mirror !== "" || DisplayState.enabledCount > 1
                                    text: "Mirror"
                                    lit: card.mon.mirror !== ""
                                    onClicked: DisplayState.toggleMirror(card.mon.name)
                                }
                                Btn {
                                    icon: Icons.rotate
                                    text: card.mon.transform ? card.mon.transform * 90 + "°" : ""
                                    square: card.mon.transform === 0
                                    lit: card.mon.transform !== 0
                                    onClicked: DisplayState.rotate(card.mon.name)
                                }
                            }
                        }
                    }
                }

                // workspaces forced onto a screen (CTRL+SUPER+n)
                ColumnLayout {
                    id: forced
                    readonly property var list: Object.keys(DisplayState.wsOverrides).sort((a, b) => a - b)
                    visible: DisplayState.multi && list.length > 0
                    Layout.fillWidth: true
                    spacing: Theme.xs
                    Repeater {
                        model: forced.list
                        delegate: RowLayout {
                            required property string modelData
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.m
                            Layout.rightMargin: Theme.m
                            PanelLabel { Layout.fillWidth: true; text: "Workspace " + modelData }
                            PanelLabel { text: DisplayState.wsOverrides[modelData] || ""; color: Theme.dim }
                        }
                    }
                    Btn { Layout.alignment: Qt.AlignRight; text: "Reset workspaces"; onClicked: DisplayState.resetAssignments() }
                }
            }
        }
    }
}
