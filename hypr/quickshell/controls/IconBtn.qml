import QtQuick
import ".."

// A flat icon button for rows and the bar: a background on hover. Click, Enter or Space; Delete or a
// right click is `secondary`.
Rectangle {
    id: btn
    property string icon: ""
    property bool filled: false
    property int iconSize: 16
    property color tone: Theme.dim
    property color hoverTone: Theme.bright
    property bool lit: false            // its thing is open
    readonly property bool hovered: mouse.containsMouse
    signal clicked()
    signal secondary()

    implicitWidth: 26
    implicitHeight: 30
    opacity: enabled ? 1 : 0.45
    color: lit || mouse.containsMouse ? Theme.raised : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (Nav.activate(e)) { if (!e.isAutoRepeat) btn.clicked(); e.accepted = true }
        else if (e.key === Qt.Key_Delete) { if (!e.isAutoRepeat) btn.secondary(); e.accepted = true }
    }
    Icon {
        anchors.centerIn: parent
        path: btn.icon
        filled: btn.filled
        size: btn.iconSize
        color: btn.lit || mouse.containsMouse ? btn.hoverTone : btn.tone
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
