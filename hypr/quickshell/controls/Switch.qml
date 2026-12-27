import QtQuick
import ".."

// A square on/off toggle. The label says what it switches. Bind `checked` and change it in `toggled`.
Item {
    id: sw
    property string text: ""
    property bool checked: false
    signal toggled()
    readonly property bool hovered: mouse.containsMouse

    implicitWidth: (label.visible ? Math.ceil(metrics.advanceWidth) + Theme.m : 0) + 40 + 4
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true
    Keys.onPressed: e => { if (Nav.activate(e)) { if (!e.isAutoRepeat) sw.toggled(); e.accepted = true } }

    TextMetrics { id: metrics; font: label.font; text: sw.text }
    Text {
        id: label
        visible: sw.text !== ""
        anchors { left: parent.left; leftMargin: 2; right: track.left; rightMargin: Theme.m; verticalCenter: parent.verticalCenter }
        text: sw.text
        elide: Text.ElideRight
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
    }
    Rectangle {
        id: track
        anchors { right: parent.right; rightMargin: 2; verticalCenter: parent.verticalCenter }
        width: 40
        height: 20
        color: sw.checked ? Theme.accent : Theme.well
        Behavior on color { ColorAnimation { duration: Theme.openMs } }
        Rectangle { visible: !sw.checked; width: parent.width; height: 2; color: Theme.wellEdge }
        Rectangle {
            x: sw.checked ? 22 : 2
            y: 2
            width: 16
            height: 16
            color: sw.checked ? Theme.bright : mouse.containsMouse ? Theme.knobOffHover : Theme.knobOff
            Behavior on x { NumberAnimation { duration: Theme.openMs; easing.type: Easing.OutCubic } }
        }
    }
    FocusRing {}
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onPressed: sw.forceActiveFocus()
        onClicked: sw.toggled()
    }
}
