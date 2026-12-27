import Quickshell
import QtQuick
import ".."

// A whole number to type over, with `prefix` and `suffix` outside the value. Click, Enter, Space or a
// digit starts editing; Enter saves, Escape restores, Up, Down and the wheel step by `step` (Up and
// Down only while editing, else they walk on through the panel). Leaving it saves a valid value and
// restores an invalid one. Bind `value` and apply `committed`.
Item {
    id: root
    property real value: 0
    property int from: 0
    property int to: 100
    property int step: 5
    property string prefix: ""
    property string suffix: ""
    property bool zeroDim: false        // 0 means off
    property int digits: 3
    readonly property bool editing: priv.editing
    readonly property bool bad: editing && input.text !== "" && !valid(input.text)
    signal committed(int v)

    QtObject { id: priv; property bool editing: false; property int before: 0 }

    function valid(t) { return /^-?\d+$/.test(t.trim()) && Number(t) >= from && Number(t) <= to }
    function begin(typed) {
        const w = root.QsWindow.window
        if (w && w.pin) w.pin()
        if (!priv.editing) {
            priv.before = Math.round(value)
            priv.editing = true
            input.text = String(priv.before)
        }
        input.forceActiveFocus()
        if (typed !== undefined) input.text = typed; else input.selectAll()
    }
    // save a valid value (unless `restore`), and stop editing
    function finish(restore) {
        if (!priv.editing) return
        const typed = input.text    // ending the edit puts `value` back in the input
        priv.editing = false
        if (restore) { if (Math.round(value) !== priv.before) committed(priv.before) }
        else if (valid(typed) && Number(typed) !== Math.round(value)) committed(Number(typed))
    }
    function nudge(d) {
        const base = editing && valid(input.text) ? Number(input.text) : Math.round(value)
        const v = Math.max(from, Math.min(to, base + d))
        if (v !== Math.round(value)) committed(v)
        if (editing) { input.text = String(v); input.selectAll() }
    }

    implicitWidth: row.implicitWidth + 18
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true
    z: bad ? 10 : 0
    Keys.onPressed: e => {
        if (priv.editing) return
        if (Nav.activate(e)) { root.begin(); e.accepted = true }
        else if (/^[0-9]$/.test(e.text)) { root.begin(e.text); e.accepted = true }
    }

    Field {
        id: back
        anchors.fill: parent
        editing: root.editing
        bad: root.bad
        hot: mouse.containsMouse
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        onPressed: root.begin()
        onWheel: w => { if (w.angleDelta.y !== 0) root.nudge(w.angleDelta.y > 0 ? root.step : -root.step) }
    }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s
        Text { visible: root.prefix !== ""; text: root.prefix; color: Theme.dim; font: input.font }
        TextInput {
            id: input
            property Item editorField: root
            width: metrics.advanceWidth + 2
            enabled: priv.editing
            horizontalAlignment: TextInput.AlignRight
            color: root.bad ? Theme.badText : root.zeroDim && !priv.editing && root.value === 0 ? Theme.dim : Theme.bright
            selectionColor: Theme.accent
            selectedTextColor: Theme.accentInk
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.bold: !(root.zeroDim && !priv.editing && root.value === 0)
            selectByMouse: true
            clip: true
            maximumLength: root.digits + 1
            Binding on text { when: !priv.editing; value: String(Math.round(root.value)); restoreMode: Binding.RestoreNone }
            onActiveFocusChanged: if (!activeFocus) root.finish(false)
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                    if (root.valid(text)) { root.finish(false); root.forceActiveFocus() }
                } else if (e.key === Qt.Key_Escape) { root.finish(true); root.forceActiveFocus() }
                else if (e.key === Qt.Key_Up) root.nudge(root.step)
                else if (e.key === Qt.Key_Down) root.nudge(-root.step)
                else return
                e.accepted = true
            }
        }
        Text { visible: root.suffix !== ""; text: root.suffix; color: Theme.dim; font: input.font }
    }
    TextMetrics { id: metrics; font: input.font; text: "0".repeat(root.digits) }
    // why it is not taken
    Rectangle {
        visible: root.bad
        anchors { top: parent.bottom; topMargin: Theme.xs; left: parent.left }
        width: tip.implicitWidth + 2 * Theme.s
        height: tip.implicitHeight + 2 * Theme.xs
        color: Theme.bad
        Text { id: tip; anchors.centerIn: parent; text: "! " + root.from + " to " + root.to; color: Theme.accentInk; font.family: Theme.font; font.pixelSize: Theme.fontSize; font.bold: true }
    }
    FocusRing { visible: Nav.ringed(root) }
}
