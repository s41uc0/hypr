import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// SUPER+A: ask what should change; Enter opens the tiled session where Claude works
// (hypr-ai). `qs ipc call ai toggle` shows/hides the box.
Scope {
    id: root
    property bool open: false

    IpcHandler {
        target: "ai"
        function toggle(): void { root.open = !root.open }
    }

    PanelWindow {
        visible: root.open
        implicitWidth: 760
        implicitHeight: 64
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            RowLayout {
                anchors { fill: parent; margins: 14 }
                spacing: 10
                Text {
                    text: "✦"
                    color: Theme.accent
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 5
                }
                TextInput {
                    id: input
                    Layout.fillWidth: true
                    color: Theme.bright
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    focus: true
                    clip: true
                    selectionColor: Theme.accent
                    onAccepted: {
                        if (text !== "") Quickshell.execDetached(["hypr-ai", text])
                        root.open = false
                    }
                    Keys.onEscapePressed: root.open = false
                    Text {
                        visible: input.text === ""
                        text: "what should change?"
                        color: Theme.dim
                        font: input.font
                    }
                }
            }
        }

        onVisibleChanged: if (visible) { input.text = ""; input.forceActiveFocus() }
    }
}
