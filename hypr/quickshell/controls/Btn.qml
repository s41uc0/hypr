import QtQuick
import ".."

// A raised button: it sinks when pressed. `lit` marks what is chosen. Click, Enter or Space;
// Delete or a right click is `secondary`.
Item {
    id: btn
    property string text: ""
    property string icon: ""            // an Icons path, before the text
    property string trailingIcon: ""    // after it
    property bool iconFilled: false
    property bool lit: false
    property color tone: Theme.text
    property bool square: false         // for a lone icon
    property int padding: 14
    readonly property color ink: lit ? Theme.accentInk : tone
    readonly property bool hovered: mouse.containsMouse
    signal clicked()
    signal secondary()

    implicitWidth: square ? 32 : row.implicitWidth + 2 * padding
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (Nav.activate(e)) { if (!e.isAutoRepeat) btn.clicked(); e.accepted = true }
        else if (e.key === Qt.Key_Delete) { if (!e.isAutoRepeat) btn.secondary(); e.accepted = true }
    }

    Rectangle {
        anchors.fill: parent
        color: btn.lit ? (mouse.containsMouse ? Theme.accentHover : Theme.accent)
                       : (mouse.containsMouse ? Theme.raisedHover : Theme.raised)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
        Rectangle {
            width: parent.width
            height: mouse.pressed ? 2 : 1
            color: mouse.pressed ? Theme.pressEdge : btn.lit ? Theme.accentLight : Theme.edgeLight
        }
        Rectangle {
            visible: !mouse.pressed
            anchors.bottom: parent.bottom
            width: parent.width
            height: 3
            color: btn.lit ? Theme.accentDark : Theme.edgeDark
        }
    }
    Row {
        id: row
        anchors.centerIn: parent
        anchors.verticalCenterOffset: mouse.pressed ? 1 : -1
        spacing: Theme.s + 2
        Icon { visible: btn.icon !== ""; path: btn.icon; filled: btn.iconFilled; color: btn.ink; anchors.verticalCenter: parent.verticalCenter }
        Text {
            visible: btn.text !== ""
            text: btn.text
            width: Math.min(implicitWidth, Math.max(0, btn.width - 8 - (btn.icon !== "" ? 24 : 0) - (btn.trailingIcon !== "" ? 21 : 0)))
            elide: Text.ElideRight
            color: btn.ink
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            anchors.verticalCenter: parent.verticalCenter
        }
        Icon { visible: btn.trailingIcon !== ""; path: btn.trailingIcon; size: 13; stroke: 2.6; color: btn.ink; anchors.verticalCenter: parent.verticalCenter }
    }
    FocusRing {}
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: btn.forceActiveFocus()
        onClicked: m => m.button === Qt.RightButton ? btn.secondary() : btn.clicked()
    }
}
