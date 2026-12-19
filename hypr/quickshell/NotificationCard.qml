import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

// One notification: summary, body, clickable action buttons, a close button.
Rectangle {
    id: card
    required property var notif
    property bool current: false   // picked with the keyboard
    property bool popup: false   // popup: clicking only hides it; centre: clicking dismisses
    property bool expanded: false
    property bool canExpand: false   // set once the body has been truncated
    signal closed()

    implicitHeight: col.implicitHeight + 24
    color: Theme.bgAlt
    border.color: current ? Theme.accent : (notif.urgency === NotificationUrgency.Critical ? Theme.bright : Theme.line)
    border.width: current ? 2 : 1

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
            visible: card.notif.actions.some(a => a.text.trim() !== "" && a.identifier !== "default")
            Layout.topMargin: 4
            spacing: 8
            Repeater {
                model: card.notif.actions
                delegate: Rectangle {
                    id: btn
                    required property var modelData
                    visible: modelData.text.trim() !== "" && modelData.identifier !== "default"
                    width: Math.max(label.implicitWidth + 28, 72)
                    height: label.implicitHeight + 12
                    radius: 4
                    color: area.pressed ? Theme.text : (area.containsMouse ? Theme.accent : Theme.line)
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: btn.modelData.text
                        color: area.containsMouse ? Theme.bg : Theme.bright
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
