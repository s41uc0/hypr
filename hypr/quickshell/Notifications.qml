import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "controls"

// notification daemon (replaces mako): popups top right with clickable actions,
// plus a notification centre (bell in the bar, `qs ipc call notifications toggle`)
Scope {
    // popups: new notifications until their timeout; they then stay in the centre
    PanelWindow {
        visible: !centre.shown && popups.anyVisible    // not behind the centre or its hover card
        screen: DisplayState.primaryScreen
        anchors { top: true; right: true }
        // below the Claude permission card (ApprovePanel.qml) while there is one
        margins { top: Theme.barHeight + Theme.s + ApproveState.cardHeight; right: Theme.m }
        implicitWidth: 340
        implicitHeight: popups.implicitHeight
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay

        ColumnLayout {
            id: popups
            width: parent.width
            spacing: Theme.s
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
                        interval: pc.notif.expireTimeout > 0 ? pc.notif.expireTimeout : 6000     // in ms, whatever the docs say
                        onTriggered: Notifs.hidePopup(pc.notif)
                    }
                }
            }
        }
    }

    // notification centre; hovering the bell shows the unread ones
    Panel {
        id: centre
        anchorName: "notifications"
        // the centre is on the primary screen: no card for a bell hovered on another one
        hoverable: !Hyprland.focusedMonitor || !DisplayState.primaryScreen || Hyprland.focusedMonitor.name === DisplayState.primaryScreen.name
        screen: DisplayState.primaryScreen
        open: Notifs.centreOpen
        onDismissed: Notifs.centreOpen = false
        onPinRequested: Notifs.centreOpen = true
        // arrows pick a notification, Enter or Space opens it, Delete dismisses it, shift+Delete clears all, Escape closes
        onOpened: { centreList.currentIndex = 0; centreList.forceActiveFocus() }
        padding: Theme.l
        implicitWidth: pinned ? 380 : 340
        implicitHeight: pinned ? 520 : unread.implicitHeight + 2 * padding

        // the hover card: the newest unread ones
        ColumnLayout {
            id: unread
            visible: !centre.pinned
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: Theme.s
            readonly property var list: Notifs.all.values.filter(n => !Notifs.seen[n.id]).slice(-3).reverse()

            PanelLabel {
                visible: unread.list.length === 0
                text: "All caught up"
                color: Theme.dim
            }
            Repeater {
                model: unread.list
                delegate: NotificationCard {
                    required property var modelData
                    Layout.fillWidth: true
                    popup: true
                    notif: modelData
                    onOpened: Notifs.open(modelData, false)
                    onClosed: modelData.dismiss()
                }
            }
        }

        ColumnLayout {
            visible: centre.pinned
            anchors.fill: parent
            spacing: Theme.m

            // reachable with the keyboard: up from the first notification, down to go back
            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.s
                Keys.onDownPressed: centreList.forceActiveFocus()
                PanelLabel {
                    Layout.fillWidth: true
                    text: "Notifications (" + Notifs.count + ")"
                    color: Theme.bright
                    font.bold: true
                }
                Btn {
                    id: clearBtn
                    text: "Clear all"
                    enabled: Notifs.count > 0
                    onClicked: Notifs.clearAll()
                }
                IconBtn {
                    icon: Icons.close
                    iconSize: 13
                    onClicked: Notifs.centreOpen = false
                }
            }

            PanelLabel {
                visible: Notifs.count === 0
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                text: "nothing here"
                color: Theme.dim
            }

            ListView {
                id: centreList
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                spacing: Theme.s
                model: Notifs.all
                keyNavigationEnabled: true
                Keys.onUpPressed: { if (currentIndex <= 0) clearBtn.forceActiveFocus(); else decrementCurrentIndex() }
                Keys.onPressed: e => {
                    const open = Nav.activate(e)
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
