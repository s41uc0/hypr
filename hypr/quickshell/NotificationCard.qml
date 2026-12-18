import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

// One notification: summary, body, clickable action buttons, a close button.
Rectangle {
    id: card
    required property var notif
    property bool popup: false   // popup: clicking only hides it; centre: clicking dismisses
    property bool expanded: false
    property bool canExpand: false   // set once the body has been truncated
    signal closed()

    implicitHeight: col.implicitHeight + 24
    color: Theme.bgAlt
    border.color: notif.urgency === NotificationUrgency.Critical ? Theme.bright : Theme.line
    border.width: 1

    MouseArea {
        anchors.fill: parent
        onClicked: card.closed()
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: card.notif.summary
                color: Theme.bright
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                text: "✕"
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                MouseArea {
                    anchors { fill: parent; margins: -6 }
                    onClicked: card.notif.dismiss()
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: card.notif.body
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            wrapMode: Text.Wrap
            maximumLineCount: card.expanded ? 1000 : (card.popup ? 3 : 4)
            elide: Text.ElideRight
            onTruncatedChanged: if (truncated) card.canExpand = true
        }
        Text {
            Layout.fillWidth: true
            visible: card.canExpand
            text: card.expanded ? "show less" : "show more"
            color: Theme.accent
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            MouseArea {
                anchors { fill: parent; margins: -4 }
                onClicked: card.expanded = !card.expanded
            }
        }
        Flow {
            Layout.fillWidth: true
            visible: card.notif.actions.length > 0
            spacing: 6
            Repeater {
                model: card.notif.actions
                delegate: Rectangle {
                    id: btn
                    required property var modelData
                    width: label.implicitWidth + 20
                    height: label.implicitHeight + 10
                    color: area.containsMouse ? Theme.line : Theme.bg
                    border.color: Theme.accent
                    border.width: 1
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: btn.modelData.text
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: { btn.modelData.invoke(); card.closed() }
                    }
                }
            }
        }
    }
}
