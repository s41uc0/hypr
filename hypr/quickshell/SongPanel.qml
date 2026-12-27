import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

// The song recogniser as a small applet of its own: the note in the bar (click scans, right click opens this), or
// `qs ipc call song toggle` (or `song scan speakers|mic` to start right away, `song auto true|false`).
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
            if (r.found) { root.show(r); over.restart(); root.remember("manual", r.title, r.artist, r.cover || "", r.number) }
        }
    }

    function listen(source) {
        if (rec.busy) return
        rec.source = source
        result = null
        rec.listen()
    }
    // ---- history: every song the applet came across, newest first (state dir, song-history.json) -------------
    property string filter: ""    // "" (all), "auto" or "manual"
    readonly property var listed: filter === "" ? past.songs : past.songs.filter(e => e.how === filter)
    function remember(how, title, artist, cover, number) {
        // the same song found again shortly after is one entry
        const last = past.songs.find(e => e.how === how)
        if (last && last.title === title && last.artist === artist && Date.now() - last.time < 600000) return
        past.songs = [{ time: Date.now(), how: how, title: title, artist: artist, cover: cover, number: number || "" }]
            .concat(past.songs).slice(0, 500)
    }
    function when(t) {
        const d = new Date(t)
        return Qt.formatDateTime(d, d.toDateString() === new Date().toDateString() ? "HH:mm" : "d MMM HH:mm")
    }
    FileView {
        path: Quickshell.statePath("song-history.json")
        blockLoading: true
        printErrors: false
        onAdapterUpdated: writeAdapter()
        JsonAdapter {
            id: past
            property var songs: []
        }
    }
    // a program's own info can arrive in pieces (title before artist): noted once it has settled
    Timer {
        id: settled
        interval: 5000
        onTriggered: if (root.own) root.remember("auto", root.own.trackTitle, root.own.trackArtist, String(root.own.trackArtUrl), "")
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
        settled.restart()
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
            if (r.found) root.remember("auto", r.title, r.artist, r.cover || "", r.number)
            if (!r.found && root.retries++ < 2) retry.restart()    // talk or an intro: try again shortly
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
        function scan(source: string): void { root.listen(source) }
        function auto(on: bool): void { root.setAuto(on) }
    }

    Panel {
        id: win
        anchorName: "song"
        // under the bar item; in the middle, where that item is, when it was not opened from there
        centered: !BarAnchor.has("song")
        open: SongState.open
        onDismissed: SongState.open = false
        implicitWidth: 320
        implicitHeight: col.implicitHeight + 2 * padding

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 8
            PanelLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: rec.busy ? "listening…" : !root.result ? "What song is this?"
                    : root.result.found ? root.result.title : root.result.error ? "failed: " + root.result.error : "no match"
                color: Theme.bright; font.bold: true; font.pixelSize: Theme.fontSize + 2
            }
            PanelLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: !!root.result && !!root.result.found
                text: !visible ? "" : root.result.artist + (root.result.number ? "  ·  Top 2000 #" + root.result.number : "")
                color: Theme.dim
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Repeater {
                    model: [{ label: "this computer", source: "speakers" }, { label: "microphone", source: "mic" }]
                    delegate: PanelButton {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        implicitHeight: 28
                        text: modelData.label
                        tone: Theme.bright
                        // dimmed rather than disabled while listening: disabling would drop the keyboard focus
                        opacity: rec.busy ? 0.4 : 1
                        onClicked: root.listen(modelData.source)
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }
            PanelRow {
                text: (saved.auto ? "◉  automatic: on" : "○  automatic: off") + (!saved.auto ? "" : autoRec.busy ? "  ·  listening…" : root.own ? "  ·  from " + root.own.identity : "")
                lit: saved.auto
                onClicked: root.setAuto(!saved.auto)
            }
            PanelLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: root.channel === "" ? "pick the only channel automatic may listen to:" : "automatic listens only to:"
                color: Theme.dim; font.pixelSize: Theme.fontSize - 1
            }
            ColumnLayout {
                Layout.fillWidth: true
                spacing: 0
                Repeater {
                    model: root.channels
                    delegate: PanelRow {
                        required property var modelData
                        lit: root.channel === modelData[0]
                        text: (lit ? "●  " : "○  ") + modelData[1]
                        onClicked: saved.channel = modelData[0]
                    }
                }
            }
            Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }
            RowLayout {
                Layout.fillWidth: true
                spacing: 4
                PanelLabel {
                    Layout.fillWidth: true
                    text: "history"
                    color: Theme.bright; font.bold: true
                }
                Repeater {
                    model: [["", "all"], ["auto", "automatic"], ["manual", "manual"]]
                    delegate: PanelButton {
                        required property var modelData
                        text: modelData[1]
                        lit: root.filter === modelData[0]
                        fontSize: Theme.fontSize - 2
                        onClicked: root.filter = modelData[0]
                    }
                }
            }
            PanelLabel {
                visible: root.listed.length === 0
                text: "nothing yet"
                color: Theme.dim; font.pixelSize: Theme.fontSize - 1
            }
            ListView {
                id: history
                Layout.fillWidth: true
                implicitHeight: Math.min(contentHeight, 260)
                visible: root.listed.length > 0
                clip: true
                spacing: 6
                boundsBehavior: Flickable.StopAtBounds
                model: root.listed
                // the arrows scroll it; at either end they move on to the next control
                activeFocusOnTab: contentHeight > height
                keyNavigationEnabled: false
                Keys.onPressed: e => {
                    const d = e.key === Qt.Key_Down || e.key === Qt.Key_PageDown ? 1
                        : e.key === Qt.Key_Up || e.key === Qt.Key_PageUp ? -1 : 0
                    if (d === 0 || (d > 0 ? atYEnd : atYBeginning)) return
                    const step = e.key === Qt.Key_PageDown || e.key === Qt.Key_PageUp ? height : 34
                    contentY = Math.max(originY, Math.min(originY + contentHeight - height, contentY + d * step))
                    e.accepted = true
                }
                Rectangle {
                    parent: history
                    anchors.fill: parent
                    color: "transparent"
                    border.color: Theme.accent
                    border.width: 1
                    visible: history.activeFocus && BarAnchor.keyboard
                }
                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width
                    spacing: 8
                    Item {
                        implicitWidth: 28; implicitHeight: 28
                        Text { anchors.centerIn: parent; text: "♪"; visible: art.status !== Image.Ready; color: Theme.dim; font.pixelSize: 16 }
                        Image { id: art; anchors.fill: parent; source: modelData.cover; sourceSize: Qt.size(56, 56); fillMode: Image.PreserveAspectCrop }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: modelData.title
                            color: Theme.bright; font.family: Theme.font; font.pixelSize: Theme.fontSize - 1
                        }
                        Text {
                            Layout.fillWidth: true; elide: Text.ElideRight
                            text: modelData.artist + (modelData.number ? "  ·  #" + modelData.number : "")
                            color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
                        }
                    }
                    Text {
                        text: root.when(modelData.time) + (modelData.how === "auto" ? "  auto" : "")
                        color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 3
                    }
                }
            }
        }
    }
}
