import QtQuick
import ".."

// A count on the corner of an icon; nothing at 0. Place it with anchors.
Rectangle {
    id: badge
    property int count: 0
    visible: count > 0
    implicitWidth: Math.max(16, n.implicitWidth + 2 * Theme.xs)
    implicitHeight: 16
    color: Theme.accent
    Text {
        id: n
        anchors.centerIn: parent
        text: badge.count > 99 ? "99+" : badge.count
        color: Theme.accentInk
        font.family: Theme.barFont
        font.pixelSize: Theme.fontSmall
        font.weight: Font.DemiBold
    }
}
