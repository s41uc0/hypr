import QtQuick
import "controls"

// One item of the bar: hover background, lit while its panel is pinned, a BarSlot when `name` is
// that panel's anchorName, and `tucked` to slide it away. Children sit in a row in the middle.
Item {
    id: item
    property string name: ""
    property bool inRow: false    // in the right-hand row
    property bool lit: false
    property bool tucked: false
    property bool plain: false     // no background: the item says its state itself
    property int padding: Theme.m
    property int minWidth: 36
    property alias spacing: row.spacing
    default property alias content: row.data
    signal clicked(var mouse)
    signal wheel(var wheel)

    implicitWidth: tucked ? 0 : Math.max(minWidth, row.implicitWidth + 2 * padding)
    Behavior on implicitWidth { NumberAnimation { duration: Theme.openMs; easing.type: Easing.OutCubic } }
    opacity: tucked ? 0 : 1
    Behavior on opacity { NumberAnimation { duration: Theme.openMs } }
    // by the implicit width: a layout stops sizing an invisible item
    visible: implicitWidth > 0
    clip: true

    Rectangle {
        anchors.fill: parent
        visible: !item.plain
        color: item.lit ? Theme.raised : hover.hovered ? Qt.alpha(Theme.text, 0.18) : Qt.alpha(Theme.text, 0)
        Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    }
    // not the MouseArea's containsMouse: that stays on after the pointer went to a panel's surface
    HoverHandler { id: hover }
    Row {
        id: row
        anchors.centerIn: parent
        spacing: Theme.s
    }
    MouseArea {
        id: mouse
        anchors.fill: parent
        enabled: !item.tucked
        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
        onClicked: m => item.clicked(m)
        onWheel: w => item.wheel(w)
    }
    BarSlot { name: item.name; inRow: item.inRow; enabled: item.name !== "" }
}
