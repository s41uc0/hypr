import Quickshell
import Quickshell.Wayland
import QtQuick

// A screen change on trial (DisplayState): "Keep it" or "Revert" at the bottom of every screen, so it can
// be answered whichever of them still shows a picture. With the panel closed it takes the keyboard:
// Enter keeps, Escape reverts. With the panel open the keyboard stays there (it has the same buttons).
Variants {
    model: Quickshell.screens

    PanelWindow {
        id: ask
        required property var modelData
        screen: modelData
        visible: DisplayState.unkept
        anchors.bottom: true
        margins.bottom: 100
        implicitWidth: buttons.width + 24
        implicitHeight: buttons.height + 24
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hypr-display-confirm"
        // taken once the screens have settled: a screen that goes away takes the focus with it, and Hyprland
        // does not hand it to another one
        WlrLayershell.keyboardFocus: !DisplayState.panelOpen && DisplayState.secondsLeft <= 8 ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.accent
            border.width: 2
            focus: true
            Keys.onPressed: e => {
                if (e.isAutoRepeat) return
                if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) DisplayState.keep()
                else if (e.key === Qt.Key_Escape) DisplayState.revert()
                else return
                e.accepted = true
            }

            Row {
                id: buttons
                anchors.centerIn: parent
                spacing: 8
                PanelButton { width: 140; implicitHeight: 32; activeFocusOnTab: false; text: "Keep it"; onClicked: DisplayState.keep() }
                PanelButton { width: 140; implicitHeight: 32; activeFocusOnTab: false; text: "Revert · " + DisplayState.secondsLeft + " s"; onClicked: DisplayState.revert() }
            }
        }
    }
}
