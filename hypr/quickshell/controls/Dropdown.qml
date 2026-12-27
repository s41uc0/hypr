import Quickshell
import QtQuick
import ".."

// Choose one from a list. The list is a popup of its own, attached under the button (above it when
// there is no room), so it pushes nothing down. Enter, Space or typing opens it; typing filters with
// fuzzy matching; Up, Down, Enter pick; Escape closes only the list. The search line shows with more
// than seven items or once something is typed.
// The window it is in must take `popup` into its focus grab: Panel does so by itself.
Item {
    id: dd
    // [{ id, text, icon, iconColor, detail, group, ticked, enabled }]: only `id` and `text` are needed
    property var items: []
    property var current: undefined     // the id of the chosen one: ticked, and the label
    property string label: ""           // instead of the chosen one's text
    property string icon: ""            // instead of the chosen one's icon
    property color iconColor: Theme.text
    property color lineColor: "transparent" // a state line along the bottom (casting)
    property int listWidth: 0           // at least this wide
    property bool keepOpen: false       // stay open after a pick
    property alias popup: popup
    property alias leading: lead.data   // something before the label (a dot)
    property bool opened: false
    property string query: ""
    property int highlight: 0
    signal picked(var id, var item)

    readonly property var chosen: items.find(i => i.id === current) || null
    readonly property var matches: {
        const out = []
        for (const i of items) { const m = mark(i.text, query); if (m !== null) out.push({ item: i, marked: m }) }
        return out
    }
    readonly property bool searching: items.length > 7 || query !== ""

    // wide enough for the longest row (the font is monospace)
    Text { id: ten; visible: false; text: "0000000000"; font.family: Theme.font; font.pixelSize: Theme.fontSize }
    readonly property int rowWidth: items.reduce((w, i) => Math.max(w, Math.ceil((i.text.length
        + (i.detail ? i.detail.length : 0)) * ten.implicitWidth / 10) + (i.icon ? 26 : 0) + 3 * Theme.m + Theme.s + 14 + 2), 0)

    function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/ /g, "&nbsp;") }
    function hit(s) { return s === "" ? "" : "<b><u><font color=\"" + Theme.bright + "\">" + esc(s) + "</font></u></b>" }
    // the text with the matched letters marked, or null when it does not match
    function mark(text, q) {
        if (q === "") return esc(text)
        const at = text.toLowerCase().indexOf(q.toLowerCase())
        if (at >= 0) return esc(text.slice(0, at)) + hit(text.slice(at, at + q.length)) + esc(text.slice(at + q.length))
        const want = q.toLowerCase().replace(/\s/g, "")
        let j = 0, out = ""
        for (const c of text) {
            if (j < want.length && c.toLowerCase() === want[j]) { out += hit(c); j++ }
            else out += esc(c)
        }
        return j === want.length ? out : null
    }

    function open(typed) {
        if (!enabled) return
        const w = dd.QsWindow.window
        if (w && w.pin) w.pin()         // a list cannot be used in a hover card
        if (w && w.closePopups) w.closePopups(dd)
        query = typed || ""
        highlight = query === "" ? Math.max(0, items.findIndex(i => i.id === current)) : 0
        if (w && w.addDropdown) w.addDropdown(dd)
        opened = true
        forceActiveFocus()
        Qt.callLater(() => list.positionViewAtIndex(highlight, ListView.Contain))
    }
    function close() {
        if (!opened) return
        opened = false
        const w = dd.QsWindow.window
        if (w && w.removeDropdown) w.removeDropdown(dd)
    }
    function pick(i) {
        const item = matches[i] ? matches[i].item : null
        if (!item || item.enabled === false) return
        if (!keepOpen) close()
        picked(item.id, item)
    }
    function move(d) {
        const n = matches.length
        if (n === 0) return
        highlight = (highlight + d + n) % n
        list.positionViewAtIndex(highlight, ListView.Contain)
    }
    // keys from the button, or from the list while the pointer is over it; true when used
    function key(e) {
        const printable = e.text.length === 1 && e.text >= " " && e.key !== Qt.Key_Delete && !(e.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier))
        if (!opened) {
            if (Nav.activate(e)) { if (!e.isAutoRepeat) open(); return true }
            if (printable) { open(e.text); return true }
            return false
        }
        if (e.key === Qt.Key_Escape) close()
        else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) { close(); return false }
        else if (e.key === Qt.Key_Up) move(-1)
        else if (e.key === Qt.Key_Down) move(1)
        else if (e.key === Qt.Key_Left || e.key === Qt.Key_Right) {}
        else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || (e.key === Qt.Key_Space && query === "")) pick(highlight)
        else if (e.key === Qt.Key_Backspace) { query = e.modifiers & Qt.ControlModifier ? "" : query.slice(0, -1); highlight = 0 }
        else if (printable) { query += e.text; highlight = 0 }
        else return false
        return true
    }
    onMatchesChanged: if (highlight >= matches.length) highlight = 0
    onFocusChanged: if (!focus) close()
    onVisibleChanged: if (!visible) close()
    Component.onDestruction: close()

    // from the label's full width, so the label can be cut to whatever width it is given
    implicitWidth: Math.min(360, 14 + 44 + labelText.implicitWidth
        + (glyphIcon.visible ? glyphIcon.width + content.spacing : 0) + (lead.visible ? lead.width + content.spacing : 0))
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true
    // an open list takes Escape before the panel does
    Keys.onShortcutOverride: e => { if (opened && e.key === Qt.Key_Escape) e.accepted = true }
    Keys.onPressed: e => { if (dd.key(e)) e.accepted = true }

    Rectangle {
        anchors.fill: parent
        color: mouse.containsMouse || dd.opened ? Theme.raisedHover : Theme.raised
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Rectangle { width: parent.width; height: mouse.pressed ? 2 : 1; color: mouse.pressed ? Theme.pressEdge : Theme.edgeLight }
        Rectangle { visible: !mouse.pressed; anchors.bottom: parent.bottom; width: parent.width; height: 3; color: Theme.edgeDark }
        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: dd.lineColor }
    }
    Row {
        id: content
        anchors { left: parent.left; leftMargin: 14; verticalCenter: parent.verticalCenter; verticalCenterOffset: -1 }
        spacing: Theme.m
        Row { id: lead; anchors.verticalCenter: parent.verticalCenter; visible: children.length > 0 }
        Icon {
            id: glyphIcon
            readonly property string p: dd.icon !== "" ? dd.icon : dd.chosen && dd.chosen.icon ? dd.chosen.icon : ""
            visible: p !== ""
            path: p
            color: dd.iconColor
            anchors.verticalCenter: parent.verticalCenter
        }
        Text {
            id: labelText
            text: dd.label !== "" ? dd.label : dd.chosen ? dd.chosen.text : ""
            width: Math.max(0, Math.min(implicitWidth, dd.width - 14 - 44
                - (glyphIcon.visible ? glyphIcon.width + content.spacing : 0) - (lead.visible ? lead.width + content.spacing : 0)))
            elide: Text.ElideRight
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            anchors.verticalCenter: parent.verticalCenter
        }
    }
    // the arrow block
    Item {
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        width: 32
        Rectangle { width: 1; height: parent.height; color: Theme.edgeDark }
        Icon {
            anchors.centerIn: parent
            path: Icons.chevronDown
            size: 12
            stroke: 3
            rotation: dd.opened ? 180 : 0
            Behavior on rotation { NumberAnimation { duration: Theme.openMs; easing.type: Easing.OutCubic } }
        }
    }
    FocusRing {}
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onPressed: dd.forceActiveFocus()
        onClicked: dd.opened ? dd.close() : dd.open()
    }

    PopupWindow {
        id: popup
        visible: dd.opened
        anchor.item: dd
        anchor.edges: Edges.Bottom | Edges.Left
        anchor.gravity: Edges.Bottom | Edges.Right
        anchor.adjustment: PopupAdjustment.FlipY | PopupAdjustment.SlideX
        implicitWidth: Math.max(dd.width, dd.listWidth, 160, Math.min(420, dd.rowWidth))
        implicitHeight: Math.max(1, search.height + Math.max(Theme.control, Math.min(308, list.contentHeight)) + 2 * Theme.xs + 2)
        color: "transparent"

        Rectangle {
            anchors.fill: parent
            color: Theme.bgAlt
            border.color: Theme.accent
            border.width: 1

            FocusScope {
                anchors { fill: parent; margins: 1 }
                focus: true
                Keys.onPressed: e => { if (dd.key(e)) e.accepted = true }

                Rectangle {
                    id: search
                    width: parent.width
                    height: dd.searching ? Theme.control : 0
                    visible: dd.searching
                    color: Theme.well
                    Icon { id: glass; anchors { left: parent.left; leftMargin: Theme.m; verticalCenter: parent.verticalCenter } path: Icons.search; size: 13; stroke: 2.6; color: Theme.dim }
                    Text {
                        id: typed
                        anchors { left: glass.right; leftMargin: Theme.s; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, parent.width - x - Theme.l)
                        elide: Text.ElideLeft
                        text: dd.query
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                    Rectangle { anchors { left: typed.right; verticalCenter: parent.verticalCenter } width: 1; height: 16; color: Theme.bright }
                }
                ListView {
                    id: list
                    anchors { left: parent.left; right: parent.right; top: search.bottom; bottom: parent.bottom; topMargin: Theme.xs; bottomMargin: Theme.xs }
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    model: dd.matches.length
                    delegate: Column {
                        id: entry
                        required property int index
                        readonly property var m: dd.matches[index] || ({ item: { text: "" }, marked: "" })
                        readonly property var item: m.item
                        readonly property bool headed: !!item.group && (index === 0 || (dd.matches[index - 1] && dd.matches[index - 1].item.group !== item.group))
                        readonly property bool hi: dd.highlight === index && item.enabled !== false
                        width: list.width
                        Text {
                            visible: entry.headed
                            height: visible ? 26 : 0
                            leftPadding: Theme.m
                            verticalAlignment: Text.AlignBottom
                            text: entry.item.group || ""
                            color: Theme.dim
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSmall
                        }
                        Rectangle {
                            width: parent.width
                            height: Theme.control
                            color: entry.hi ? Theme.raised : "transparent"
                            opacity: entry.item.enabled === false ? 0.45 : 1
                            Icon {
                                id: itemIcon
                                visible: !!entry.item.icon
                                anchors { left: parent.left; leftMargin: Theme.m; verticalCenter: parent.verticalCenter }
                                path: entry.item.icon || ""
                                color: entry.item.iconColor || Theme.text
                            }
                            Text {
                                anchors {
                                    left: itemIcon.visible ? itemIcon.right : parent.left; leftMargin: Theme.m
                                    right: detail.left; rightMargin: Theme.m; verticalCenter: parent.verticalCenter
                                }
                                textFormat: Text.StyledText
                                text: entry.m.marked
                                elide: Text.ElideRight
                                color: Theme.text
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                            }
                            Text {
                                id: detail
                                anchors { right: tick.left; rightMargin: Theme.s; verticalCenter: parent.verticalCenter }
                                text: entry.item.detail || ""
                                color: entry.hi ? Theme.text : Theme.dim
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                            }
                            Icon {
                                id: tick
                                anchors { right: parent.right; rightMargin: Theme.m; verticalCenter: parent.verticalCenter }
                                size: 14
                                stroke: 3
                                path: Icons.check
                                color: Theme.accentLight
                                opacity: entry.item.ticked || (dd.current !== undefined && entry.item.id === dd.current) ? 1 : 0
                            }
                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                onPositionChanged: dd.highlight = entry.index
                                onClicked: dd.pick(entry.index)
                            }
                        }
                    }
                    Text {
                        visible: dd.matches.length === 0
                        x: Theme.m
                        height: Theme.control
                        verticalAlignment: Text.AlignVCenter
                        width: parent.width - 2 * Theme.m
                        elide: Text.ElideRight
                        text: dd.query === "" ? "nothing here" : "nothing matches “" + dd.query + "”"
                        color: Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                    }
                }
            }
        }
    }
}
