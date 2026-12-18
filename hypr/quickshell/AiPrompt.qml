import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// SUPER+A: type what to change, watch Claude do it. `qs ipc call ai toggle` shows/hides it.
//
// The job (`hypr-ai --run`) runs detached from this shell, because applying a change can
// restart the shell. It writes ~/.local/state/hypr-ai/live.log, which is followed here;
// a last line "[[hypr-ai: done]]" or "[[hypr-ai: failed]]" ends the run. After a restart
// this file is checked, so a run that is still going reopens the overlay.
Scope {
    id: root
    property bool open: false
    property bool running: false
    property string output: ""
    readonly property string livePath: Quickshell.env("HOME") + "/.local/state/hypr-ai/live.log"

    IpcHandler {
        target: "ai"
        function toggle(): void { root.open = !root.open }
        function run(prompt: string): void { root.open = true; root.start(prompt) }
    }

    Process {
        id: follow
        command: ["tail", "-n", "+1", "-F", root.livePath]
        stdout: SplitParser { onRead: line => root.onLine(line) }
    }

    function onLine(line) {
        if (line.startsWith("[[hypr-ai: ")) {
            running = false
            if (line.indexOf("done") >= 0) closeLater.start()
            else output += "\nFailed, rolled back to the previous config. Escape closes.\n"
            return
        }
        output += line + "\n"
    }

    // after a restart of this shell: pick up a run that is still going
    Process {
        id: check
        command: ["sh", "-c", "test -s \"$1\" && ! tail -n 1 \"$1\" | grep -q '^\\[\\[hypr-ai: '", "sh", root.livePath]
        onExited: code => {
            if (code === 0) { root.running = true; root.output = ""; root.open = true; follow.running = true }
        }
    }
    Component.onCompleted: check.running = true

    Timer { id: followDelay; interval: 600; onTriggered: follow.running = true }
    Timer { id: closeLater; interval: 3000; onTriggered: if (!root.running) root.open = false }

    function start(prompt) {
        if (prompt === "" || running) return
        output = ""
        running = true
        follow.running = false
        Quickshell.execDetached(["env", "HYPR_AI_UI=1", "setsid", "-f", "hypr-ai", "--run", prompt])
        followDelay.start()   // after the script has emptied live.log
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
                        onAccepted: root.start(text)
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

        onVisibleChanged: {
            if (visible) {
                input.text = ""
                input.forceActiveFocus()
                if (!root.running) root.output = ""
            } else if (!root.running) {
                follow.running = false
            }
        }
    }
}
