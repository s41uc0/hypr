import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// SUPER+A: type what to change, watch Claude do it. `qs ipc call ai toggle` shows/hides it.
Scope {
    id: root
    property bool open: false
    property bool running: false
    property string output: ""

    IpcHandler {
        target: "ai"
        function toggle(): void { root.open = !root.open }
    }

    Process {
        id: job
        environment: ({ HYPR_AI_UI: "1" })
        stdout: SplitParser { onRead: line => root.output += line + "\n" }
        stderr: SplitParser { onRead: line => root.output += line + "\n" }
        onExited: code => {
            root.running = false
            if (code === 0) closeLater.start()
            else root.output += "\nFailed (rolled back). Escape closes.\n"
        }
    }
    Timer { id: closeLater; interval: 3000; onTriggered: if (!root.running) root.open = false }

    function start(prompt) {
        if (prompt === "" || running) return
        output = ""
        running = true
        job.command = ["hypr-ai", "--run", prompt]
        job.running = true
    }

    PanelWindow {
        visible: root.open
        implicitWidth: 760
        implicitHeight: root.running || root.output !== "" ? 460 : 64
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            ColumnLayout {
                anchors { fill: parent; margins: 14 }
                spacing: 12

                RowLayout {
                    Layout.fillWidth: true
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
                        enabled: !root.running
                        focus: true
                        clip: true
                        selectionColor: Theme.accent
                        onAccepted: { root.start(text); }
                        Keys.onEscapePressed: root.open = false
                        Text {
                            visible: input.text === "" && !root.running
                            text: "what should change?"
                            color: Theme.dim
                            font: input.font
                        }
                    }
                }

                Flickable {
                    id: flick
                    visible: root.output !== ""
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    contentHeight: log.implicitHeight
                    clip: true
                    onContentHeightChanged: contentY = Math.max(0, contentHeight - height)
                    Text {
                        id: log
                        width: flick.width
                        text: root.output
                        color: Theme.text
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                        wrapMode: Text.Wrap
                    }
                }
            }
        }
        onVisibleChanged: if (visible) { input.text = ""; input.forceActiveFocus(); if (!root.running) root.output = "" }
    }
}
