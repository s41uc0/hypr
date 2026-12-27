import QtQuick
import ".."

// The sunken look of anything typed in, with a line along the bottom that says its state.
// Internal: use NumberField or TextField.
Rectangle {
    id: field
    property bool editing: false
    property bool bad: false
    property bool hot: false
    property color idleLine: Theme.accent
    implicitHeight: Theme.control
    color: hot ? Theme.wellHover : Theme.well
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    Rectangle { width: parent.width; height: 2; color: Theme.wellEdge }
    Rectangle {
        anchors.bottom: parent.bottom
        width: parent.width
        height: field.bad || field.editing ? 4 : 2
        color: field.bad ? Theme.bad : field.editing ? Theme.change : field.idleLine
    }
}
