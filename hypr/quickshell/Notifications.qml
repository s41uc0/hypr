import Quickshell
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// notification daemon (replaces mako): popups top right with clickable actions,
// plus a notification centre (bell in the bar, `qs ipc call notifications toggle`)
Scope {
    // popups: new notifications until their timeout; they then stay in the centre
    PanelWindow {
        visible: !Notifs.centreOpen && popups.anyVisible
        anchors { top: true; right: true }
        margins { top: Theme.barHeight + 8; right: 12 }
        implicitWidth: 340
        implicitHeight: popups.implicitHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay

        ColumnLayout {
            id: popups
            width: parent.width
            spacing: 8
            readonly property bool anyVisible: {
                for (const n of Notifs.all.values) if (Notifs.popupVisible(n)) return true
                return false
            }

            Repeater {
                model: Notifs.all
                delegate: NotificationCard {
                    id: pc
                    required property var modelData
                    Layout.fillWidth: true
                    popup: true
                    visible: Notifs.popupVisible(modelData)
                    Layout.preferredHeight: visible ? implicitHeight : 0
                    notif: modelData
                    onClosed: Notifs.hidePopup(modelData)
                    Timer {
                        running: pc.visible && pc.notif.urgency !== 2
                        interval: pc.notif.expireTimeout > 0 ? pc.notif.expireTimeout * 1000 : 6000
                        onTriggered: Notifs.hidePopup(pc.notif)
                    }
                }
            }
        }
    }

    // notification centre
    PanelWindow {
        visible: Notifs.centreOpen
        anchors { top: true; right: true }
        margins { top: Theme.barHeight + 8; right: 12 }
        implicitWidth: 380
        implicitHeight: 520
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            ColumnLayout {
                anchors { fill: parent; margins: 12 }
                spacing: 10

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        Layout.fillWidth: true
                        text: "Notifications (" + Notifs.count + ")"
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        font.bold: true
                    }
                    Text {
                        text: "clear all"
                        color: Theme.accent
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        MouseArea { anchors { fill: parent; margins: -4 } onClicked: Notifs.clearAll() }
                    }
                    Text {
                        text: "✕"
                        color: Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        MouseArea { anchors { fill: parent; margins: -4 } onClicked: Notifs.centreOpen = false }
                    }
                }

                Text {
                    visible: Notifs.count === 0
                    Layout.fillWidth: true
                    horizontalAlignment: Text.AlignHCenter
                    text: "nothing here"
                    color: Theme.dim
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }

                ListView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 8
                    model: Notifs.all
                    delegate: NotificationCard {
                        required property var modelData
                        width: ListView.view.width
                        notif: modelData
                        onClosed: modelData.dismiss()
                    }
                }
            }
        }
    }
}
