import Quickshell
import QtQuick
import ".."

// A line of text: names, passwords, PINs, a search. Typing starts as soon as it has the focus.
// `accepted` on Enter; `committed` on Enter or when it is left with a changed, valid text; Escape
// restores a changed text, and then `cancelled` (with `holdsEscape` the panel does not see that one:
// for a field that goes away on Escape).
FocusScope {
    id: root
    property string value: ""           // what it shows until it is typed in
    property alias text: input.text     // what is in it now
    property string prefix: ""
    property string placeholder: ""     // only where the field cannot be told apart without it
    property bool password: false
    property alias maxLength: input.maximumLength
    property bool valid: true           // bind to `text`: red line and no commit when false
    property bool holdsEscape: false
    readonly property bool editing: input.activeFocus
    signal accepted(string text)
    signal committed(string text)
    signal cancelled()

    property string before: ""
    function commit() { if (valid && input.text !== before) { before = input.text; committed(input.text) } }
    function focusInput() { input.forceActiveFocus(); input.selectAll() }
    function clear() { before = ""; input.text = "" }
    onValueChanged: if (!input.activeFocus) { input.text = value; before = value }
    Component.onCompleted: { input.text = value; before = value }

    implicitWidth: 200
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45

    Field {
        anchors.fill: parent
        editing: input.activeFocus
        bad: !root.valid
        hot: mouse.containsMouse
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.IBeamCursor
        onPressed: input.forceActiveFocus()
    }
    Text {
        id: pre
        visible: root.prefix !== ""
        anchors { left: parent.left; leftMargin: 9; verticalCenter: parent.verticalCenter }
        text: root.prefix
        color: Theme.dim
        font: input.font
    }
    TextInput {
        id: input
        property Item editorField: root
        focus: true
        activeFocusOnTab: true
        anchors {
            left: pre.visible ? pre.right : parent.left; leftMargin: pre.visible ? Theme.s : 9
            right: parent.right; rightMargin: 9; verticalCenter: parent.verticalCenter
        }
        color: root.valid ? Theme.bright : Theme.badText
        selectionColor: Theme.accent
        selectedTextColor: Theme.accentInk
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        selectByMouse: true
        clip: true
        echoMode: root.password ? TextInput.Password : TextInput.Normal
        onActiveFocusChanged: if (activeFocus) { const w = root.QsWindow.window; if (w && w.pin) w.pin(); root.before = text } else if (!root.password) root.commit()
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) {
                if (root.valid) { root.commit(); root.accepted(text) }
                e.accepted = true
            } else if (e.key === Qt.Key_Escape) {
                if (text !== root.before) { text = root.before; e.accepted = true }
                else { e.accepted = root.holdsEscape; root.cancelled() }
            }
        }
        Text {
            visible: input.text === "" && root.placeholder !== ""
            width: parent.width
            elide: Text.ElideRight
            text: root.placeholder
            color: Theme.dim
            font: input.font
        }
    }
}
