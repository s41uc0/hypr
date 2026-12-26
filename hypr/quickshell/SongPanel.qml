import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// The song recogniser as a small applet of its own, not in the bar:
// `qs ipc call song toggle` (or `song listen speakers|mic` to start right away, `song auto true|false`).
// It listens only when asked. With "automatic" on it also listens by itself, but to the one chosen
// channel and nothing else (kept in the state dir, song.json).
Scope {
    id: root
    property bool open: false
    property var result: null

    property var channels: []    // [[node name, label]]

    SongRecognizer { id: rec; onDone: r => root.result = r }

    FileView {
        id: file
        path: Quickshell.statePath("song.json")
        blockLoading: true
        printErrors: false
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: saved
            property bool auto: false
            property string channel: ""    // node name; chosen below, "Music" when there is one
        }
    }

    SongRecognizer {
        id: autoRec
        source: "sink:" + saved.channel
        onDone: r => {
            if (!saved.auto) return
            // silence or talk keeps the last song on screen
            if (r.found || r.error) root.result = r
            again.interval = 1000 * (r.found ? Math.max(20, Math.min(150, r.duration ? r.left + 8 : 60)) : 30)
            again.restart()
        }
    }
    Timer { id: again; onTriggered: root.autoListen() }
    function autoListen() { if (saved.auto && saved.channel !== "") autoRec.listen() }
    function restartAuto() { again.stop(); autoRec.stop(); Qt.callLater(autoListen) }
    function setAuto(on) { saved.auto = on; restartAuto() }
    Component.onCompleted: autoListen()

    Process {
        id: list
        running: true
        command: ["python3", Quickshell.shellPath("song.py"), "channels"]
        stdout: StdioCollector {
            onStreamFinished: {
                try { root.channels = JSON.parse(text) } catch (e) { return }
                if (saved.channel !== "") return
                const music = root.channels.find(c => c[1].toLowerCase() === "music")
                if (music) { saved.channel = music[0]; root.autoListen() }
            }
        }
    }
    onOpenChanged: if (open) list.running = true
    function listen(source) {
        if (rec.busy) return
        rec.source = source
        result = null
        rec.listen()
    }

    IpcHandler {
        target: "song"
        function toggle(): void { root.open = !root.open }
        function listen(source: string): void { root.open = true; root.listen(source) }
        function auto(on: bool): void { root.setAuto(on) }
    }

    HyprlandFocusGrab {
        windows: [win]
        active: root.open
        onCleared: root.open = false
    }

    PanelWindow {
        id: win
        visible: root.open
        anchors.top: true
        margins.top: Theme.barHeight + 4
        implicitWidth: 320
        implicitHeight: col.implicitHeight + 24
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Rectangle {
            anchors.fill: parent
            radius: 8
            color: Theme.bg
            border.color: Theme.dim
            border.width: 1
            focus: true
            Keys.onEscapePressed: root.open = false

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: rec.busy ? "listening…" : !root.result ? "What song is this?"
                        : root.result.found ? root.result.title : root.result.error ? "failed: " + root.result.error : "no match"
                    color: Theme.bright; font.bold: true; font.family: Theme.barFont; font.pixelSize: Theme.fontSize + 2
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    visible: !!root.result && !!root.result.found
                    text: !visible ? "" : root.result.artist + (root.result.number ? "  ·  Top 2000 #" + root.result.number : "")
                    color: Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    Repeater {
                        model: [{ label: "this computer", source: "speakers" }, { label: "microphone", source: "mic" }]
                        delegate: Rectangle {
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 30
                            radius: 15
                            color: "transparent"
                            border.color: Theme.dim
                            border.width: 1
                            opacity: rec.busy ? 0.4 : 1
                            Text {
                                anchors.centerIn: parent
                                text: modelData.label
                                color: Theme.bright; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                            }
                            MouseArea { anchors.fill: parent; onClicked: root.listen(modelData.source) }
                        }
                    }
                }
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.dim; opacity: 0.4 }
                Text {
                    Layout.fillWidth: true
                    text: (saved.auto ? "◉  automatic: on" : "○  automatic: off") + (saved.auto && autoRec.busy ? "  ·  listening…" : "")
                    color: saved.auto ? Theme.bright : Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                    MouseArea { anchors.fill: parent; onClicked: root.setAuto(!saved.auto) }
                }
                Text {
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    text: saved.channel === "" ? "pick the only channel automatic may listen to:" : "automatic listens only to:"
                    color: Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize - 1
                }
                Repeater {
                    model: root.channels
                    delegate: Text {
                        required property var modelData
                        readonly property bool chosen: saved.channel === modelData[0]
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (chosen ? "●  " : "○  ") + modelData[1]
                        color: chosen ? Theme.bright : Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                        MouseArea { anchors.fill: parent; onClicked: { saved.channel = modelData[0]; root.restartAuto() } }
                    }
                }
            }
        }
    }
}
