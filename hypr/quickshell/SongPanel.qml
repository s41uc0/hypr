import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// The song recogniser as a small applet of its own: the note in the bar, or
// `qs ipc call song toggle` (or `song listen speakers|mic` to start right away, `song auto true|false`).
// It listens only when asked. With "automatic" on it also listens by itself, but to the one chosen
// channel and nothing else (kept in the state dir, song.json).
Scope {
    id: root
    property var result: null

    // the mixer's channels: System output and its outputs, under the names they have there
    readonly property var channels: [AudioState.cfg.system].concat(AudioState.cfg.outputs)
        .map(o => [o.id === "system" ? "system" : "hypr_out_" + o.id, o.name])
    // the one chosen for automatic; until one is picked, the channel called Music
    readonly property string channel: saved.channel !== "" ? saved.channel
        : (channels.find(c => c[1].toLowerCase() === "music") || [""])[0]
    onChannelChanged: restartAuto()

    Binding { target: SongState; property: "auto"; value: saved.auto }

    SongRecognizer { id: rec; onDone: r => { root.result = r; root.show(r) } }

    // the bar shows a recognised song until it should be over
    function show(r) {
        if (!r.found) return
        SongState.title = r.title
        SongState.artist = r.artist
        SongState.cover = r.cover || ""
        over.interval = 1000 * (r.duration ? r.left + 15 : 180)
        over.restart()
    }
    Timer { id: over; onTriggered: SongState.title = "" }

    FileView {
        id: file
        path: Quickshell.statePath("song.json")
        blockLoading: true
        printErrors: false
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: saved
            property bool auto: false
            property string channel: ""    // "system" or a mixer output's node name
        }
    }

    SongRecognizer {
        id: autoRec
        source: root.channel === "system" ? "speakers" : "sink:" + root.channel
        onDone: r => {
            if (!saved.auto) return
            // silence or talk keeps the last song on screen
            if (r.found || r.error) root.result = r
            root.show(r)
            if (r.silent) SongState.title = ""    // the channel stopped playing
            again.interval = 1000 * (r.found ? Math.max(20, Math.min(150, r.duration ? r.left + 8 : 60)) : 30)
            again.restart()
        }
    }
    Timer { id: again; onTriggered: root.autoListen() }
    function autoListen() { if (saved.auto && channel !== "") autoRec.listen() }
    function restartAuto() { again.stop(); autoRec.stop(); Qt.callLater(autoListen) }
    function setAuto(on) { saved.auto = on; restartAuto() }
    Component.onCompleted: autoListen()

    IpcHandler {
        target: "song"
        function toggle(): void { SongState.open = !SongState.open }
        function listen(source: string): void { SongState.open = true; root.listen(source) }
        function auto(on: bool): void { root.setAuto(on) }
    }

    HyprlandFocusGrab {
        windows: [win]
        active: SongState.open
        onCleared: SongState.open = false
    }

    PanelWindow {
        id: win
        visible: SongState.open
        // under the bar item; centred when it was not opened from there
        anchors { top: true; left: BarAnchor.has("song") }
        margins { top: Theme.barHeight + 4; left: BarAnchor.left("song", implicitWidth, win.screen ? win.screen.width : 1280) }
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
            Keys.onEscapePressed: SongState.open = false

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
                    text: root.channel === "" ? "pick the only channel automatic may listen to:" : "automatic listens only to:"
                    color: Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize - 1
                }
                Repeater {
                    model: root.channels
                    delegate: Text {
                        required property var modelData
                        readonly property bool chosen: root.channel === modelData[0]
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: (chosen ? "●  " : "○  ") + modelData[1]
                        color: chosen ? Theme.bright : Theme.dim; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                        MouseArea { anchors.fill: parent; onClicked: saved.channel = modelData[0] }
                    }
                }
            }
        }
    }
}
