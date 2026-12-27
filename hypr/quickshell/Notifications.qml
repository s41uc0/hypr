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
        screen: DisplayState.primaryScreen
        anchors { top: true; right: true }
        // below the Claude permission card (ApprovePanel.qml) while there is one
        margins { top: Theme.barHeight + 8 + ApproveState.cardHeight; right: 12 }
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
                    onOpened: Notifs.open(modelData, true)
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
        screen: DisplayState.primaryScreen
        // under the bell when it was clicked, at the right edge otherwise
        anchors { top: true; left: BarAnchor.has("notifications"); right: !BarAnchor.has("notifications") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("notifications", implicitWidth, screen ? screen.width : 1280) }
        implicitWidth: 380
        implicitHeight: 520
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        // arrows pick a notification, Enter or Space opens it, Delete dismisses it, shift+Delete clears all, Escape closes
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand
        onVisibleChanged: if (visible) { centreList.currentIndex = 0; centreList.forceActiveFocus() }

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
                    // reachable with the keyboard: up from the first notification, left and right between these, down to go back
                    Text {
                        id: clearBtn
                        text: "clear all"
                        color: activeFocus ? Theme.bright : Theme.accent
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        font.underline: activeFocus
                        activeFocusOnTab: true
                        Keys.onPressed: e => {
                            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { Notifs.clearAll(); e.accepted = true }
                            else if (e.key === Qt.Key_Right) { closeBtn.forceActiveFocus(); e.accepted = true }
                            else if (e.key === Qt.Key_Down) { centreList.forceActiveFocus(); e.accepted = true }
                            else if (e.key === Qt.Key_Escape) { Notifs.centreOpen = false; e.accepted = true }
                        }
                        MouseArea { anchors { fill: parent; margins: -4 } onClicked: Notifs.clearAll() }
                    }
                    Text {
                        id: closeBtn
                        text: "✕"
                        color: activeFocus ? Theme.bright : Theme.dim
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        activeFocusOnTab: true
                        Keys.onPressed: e => {
                            if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { Notifs.centreOpen = false; e.accepted = true }
                            else if (e.key === Qt.Key_Left) { clearBtn.forceActiveFocus(); e.accepted = true }
                            else if (e.key === Qt.Key_Down) { centreList.forceActiveFocus(); e.accepted = true }
                            else if (e.key === Qt.Key_Escape) { Notifs.centreOpen = false; e.accepted = true }
                        }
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
                    id: centreList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 8
                    model: Notifs.all
                    keyNavigationEnabled: true
                    Keys.onEscapePressed: Notifs.centreOpen = false
                    Keys.onUpPressed: { if (currentIndex <= 0) clearBtn.forceActiveFocus(); else decrementCurrentIndex() }
                    Keys.onPressed: e => {
                        const open = e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space
                        if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) { Notifs.clearAll(); e.accepted = true }
                        else if (e.key === Qt.Key_Delete && currentItem) { currentItem.notif.dismiss(); e.accepted = true }
                        else if (open && currentItem) { Notifs.open(currentItem.notif, false); e.accepted = true }
                    }
                    delegate: NotificationCard {
                        required property var modelData
                        width: ListView.view.width
                        notif: modelData
                        current: ListView.isCurrentItem && ListView.view.activeFocus
                        onOpened: Notifs.open(modelData, false)
                        onClosed: modelData.dismiss()
                    }
                }
            }
        }
    }
}
