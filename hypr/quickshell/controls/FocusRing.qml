import QtQuick
import ".."

// The keyboard focus of the control it is in: a light outline just inside its edge.
Rectangle {
    property Item target: parent
    anchors.fill: parent
    color: "transparent"
    border.width: 2
    border.color: Theme.focusRing
    visible: Nav.ringed(target)
    z: 20
}
