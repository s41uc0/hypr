import Quickshell.Services.Mpris
import QtQuick
import "controls"

// Music controls in the bar while a media player (MPRIS) has a track: cover, title, play/pause, and
// next on hover (its place is always kept, so nothing moves under the pointer).
Item {
    id: media
    property real room: 0       // how wide it may be; the title gives way first
    readonly property var player: {
        const list = Mpris.players.values.filter(p => p.trackTitle !== "")
        return list.find(p => p.isPlaying) || list[0] || null
    }
    readonly property real fixed: 22 + play.width + next.width + 3 * Theme.s + Theme.m
    readonly property real titleRoom: Math.max(0, Math.min(160, room - fixed))

    visible: player !== null && room >= fixed
    implicitWidth: row.implicitWidth + Theme.m

    HoverHandler { id: over }
    Row {
        id: row
        anchors.verticalCenter: parent.verticalCenter
        spacing: Theme.s

        Item {
            width: 22; height: 22
            anchors.verticalCenter: parent.verticalCenter
            Icon {
                anchors.centerIn: parent
                visible: cover.status !== Image.Ready
                path: Icons.note
                color: Theme.dim
            }
            Image {
                id: cover
                anchors.fill: parent
                sourceSize: Qt.size(44, 44)
                source: media.player ? media.player.trackArtUrl : ""
                fillMode: Image.PreserveAspectCrop
                asynchronous: true
            }
        }
        Text {
            visible: media.titleRoom >= 40
            anchors.verticalCenter: parent.verticalCenter
            width: Math.min(implicitWidth, media.titleRoom)
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: media.player ? media.player.trackTitle : ""
            color: Theme.text
            font.family: Theme.barFont
            font.pixelSize: Theme.fontSize
        }
        IconBtn {
            id: play
            activeFocusOnTab: false
            anchors.verticalCenter: parent.verticalCenter
            filled: true
            iconSize: 13
            tone: Theme.text
            enabled: media.player !== null && media.player.canTogglePlaying
            icon: media.player && media.player.isPlaying ? Icons.pause : Icons.play
            onClicked: media.player.togglePlaying()
        }
        IconBtn {
            id: next
            activeFocusOnTab: false
            anchors.verticalCenter: parent.verticalCenter
            filled: true
            iconSize: 13
            tone: Theme.text
            icon: Icons.next
            readonly property bool usable: media.player !== null && media.player.canGoNext
            enabled: usable && over.hovered
            opacity: usable && over.hovered ? 1 : 0
            Behavior on opacity { NumberAnimation { duration: Theme.hoverMs } }
            onClicked: media.player.next()
        }
    }
}
