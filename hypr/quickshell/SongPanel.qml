import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// The song recogniser as a small applet of its own: the note in the bar (click scans, right click opens this), or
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
    onSourceChanged: restartAuto()

    Binding { target: SongState; property: "auto"; value: saved.auto }

    SongRecognizer {
        id: rec
        onDone: r => {
            root.result = r
            if (r.found) { root.show(r); over.restart() }
            else SongState.nothing()
        }
    }

    function listen(source) {
        if (rec.busy) return
        rec.source = source
        result = null
        rec.listen()
    }
    function put(title, artist, cover) {
        SongState.title = title
        SongState.artist = artist
        SongState.cover = cover
    }
    function show(r) { if (r.found) put(r.title, r.artist, r.cover || "") }
    // without automatic nothing tells when the song is over: a scanned one stays in the bar for a minute
    Timer { id: over; interval: 60000; onTriggered: if (!saved.auto) root.put("", "", "") }

    Binding { target: SongState; property: "scanning"; value: rec.busy || autoRec.busy }
    Connections { target: SongState; function onScan() { root.listen("speakers") } }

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

    // ---- automatic --------------------------------------------------------------------------------------
    // the programs that feed the chosen channel (through the mixer's loopbacks and monitors)
    function feeders(node, seen) {
        let out = []
        if (!node || seen[node.name]) return out
        seen[node.name] = true
        for (const g of Pipewire.linkGroups.values) {
            const from = g.source
            if (!from || !g.target || g.target.id !== node.id) continue
            if (from.name.startsWith("output.hypr-")) out = out.concat(feeders(AudioState.byName["input." + from.name.slice(7)], seen))
            else if (AudioState.playbacks.some(n => n.id === from.id)) out.push(AudioState.appName(from))
            else if (from.isSink) out = out.concat(feeders(from, seen))
        }
        return out
    }
    // a program there that is playing and says itself what (MPRIS): then there is nothing to scan
    readonly property var own: {
        if (!saved.auto || channel === "") return null
        const apps = channel === "system" ? AudioState.playbacks.map(n => AudioState.appName(n)) : feeders(AudioState.byName[channel], {})
        for (const a of apps) {
            const p = AudioState.playerFor(a)
            if (p && p.isPlaying && p.trackTitle && p.trackArtist) return p
        }
        return null
    }
    readonly property string ownSong: own ? own.trackTitle + "\n" + own.trackArtist + "\n" + own.trackArtUrl : ""
    onOwnSongChanged: {
        if (!saved.auto) return
        if (ownSong === "") put("", "", "")
        else put(own.trackTitle, own.trackArtist, String(own.trackArtUrl))
    }

    // else watch the channel (on this computer only) and scan when the song may have changed
    readonly property bool watching: saved.auto && channel !== "" && own === null
    readonly property string source: channel === "system" ? "speakers" : "sink:" + channel
    property int retries: 0
    SongRecognizer {
        id: autoRec
        source: root.source
        onDone: r => {
            if (!root.watching) return
            if (r.found || r.error) root.result = r
            root.show(r)
            if (r.silent) root.put("", "", "")
            else if (!r.found && root.retries++ < 2) retry.restart()    // talk or an intro: try again shortly
        }
    }
    Timer { id: retry; interval: 20000; onTriggered: if (root.watching) autoRec.listen() }
    Process {
        id: watcher
        command: ["python3", Quickshell.shellPath("song.py"), "watch", root.source]
        stdout: SplitParser {
            onRead: line => {
                if (line === "change") { root.retries = 0; retry.stop(); autoRec.listen() }
                else if (line === "silent") { retry.stop(); root.put("", "", "") }
            }
        }
    }
    function restartAuto() { retry.stop(); autoRec.stop(); watcher.running = false; Qt.callLater(sync) }
    function sync() { watcher.running = watching }
    onWatchingChanged: restartAuto()
    // the channel may not be there yet (login, mixer restart)
    Timer { interval: 10000; repeat: true; running: root.watching && !watcher.running; onTriggered: root.sync() }
    function setAuto(on) { saved.auto = on; if (!on) put("", "", "") }
    Component.onCompleted: sync()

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
                    text: (saved.auto ? "◉  automatic: on" : "○  automatic: off") + (!saved.auto ? "" : autoRec.busy ? "  ·  listening…" : root.own ? "  ·  from " + root.own.identity : "")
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
