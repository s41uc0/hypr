import Quickshell
import Quickshell.Io
import Quickshell.Services.Mpris
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts
import "controls"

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
            if (r.found) { root.show(r); root.scrobble(r); over.restart(); root.remember("manual", r.title, r.artist, r.cover || "", r.number) }
        }
    }

    function listen(source) {
        if (rec.busy) return
        rec.source = source === "speakers" && castSink !== "" ? castSink : source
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

    // ---- Last.fm (lastfm.sh; one time setup: run `quickshell/lastfm.sh auth`): recognised songs only, "now playing"
    // at once and a scrobble when it is still the song 45s later. What Spotify and Feishin play they scrobble
    // themselves, so that is left to them.
    property var pending: null     // { artist, title, start (unix time the song began) }
    function lastfm(args) { Quickshell.execDetached(["sh", Quickshell.shellPath("lastfm.sh")].concat(args)) }
    function bare(t) { return t.toLowerCase().replace(/\(.*?\)|\[.*?\]| - .*/g, "").replace(/[^a-z0-9]/g, "") }
    function scrobblesItself(title) {
        return Mpris.players.values.some(p => p.isPlaying && /spotify|feishin/i.test(p.identity + " " + p.dbusName) && bare(p.trackTitle) === bare(title))
    }
    function scrobble(r) {
        const key = r.artist + "\u0000" + r.title
        // the same song heard again (a rescan) is not a second play
        if (scrobblesItself(r.title) || (key === saved.lastKey && Date.now() - saved.lastTime < 600000)) return
        if (pending && pending.title === r.title && pending.artist === r.artist && listened.running) return
        pending = { artist: r.artist, title: r.title, start: Math.floor(Date.now() / 1000 - (r.position || 0)) }
        lastfm(["now", r.artist, r.title])
        listened.restart()
    }
    Timer {
        id: listened
        interval: 45000
        onTriggered: {
            const p = root.pending
            if (!p || SongState.title !== p.title || root.scrobblesItself(p.title)) return
            saved.lastKey = p.artist + "\u0000" + p.title; saved.lastTime = Date.now()
            root.lastfm(["scrobble", p.artist, p.title, String(p.start)])
        }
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
            property string lastKey: ""    // the last scrobble (artist and title, when): a restarted shell hears
            property real lastTime: 0      // the same song again, which is not a second play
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
    // a cast takes the sound away from here: a window's program plays into the cast's own output (and its copies in
    // the channels are muted), a cast output keeps it to itself. Then that is where the music is to be heard.
    readonly property string castSink: AudioState.windowApps.length > 0 ? "sink:hypr_cast_win"
        : CastState.castingAudio && CastState.castOid !== "" ? "sink:hypr_out_" + CastState.castOid : ""
    function appsOf(o) { return o ? o.channels.filter(c => c.kind === "app").map(c => c.key) : [] }
    readonly property string source: {
        const plain = channel === "system" ? "speakers" : "sink:" + channel
        if (castSink === "" || channel === "system") return castSink || plain
        const cast = AudioState.windowApps.length > 0 ? AudioState.windowApps : appsOf(AudioState.outById(CastState.castOid))
        return appsOf(AudioState.outById(channel.slice(9))).some(k => cast.includes(k)) ? castSink : plain
    }
    property int retries: 0
    SongRecognizer {
        id: autoRec
        source: root.source
        onDone: r => {
            if (!root.watching) return
            if (r.found || r.error) root.result = r
            root.show(r)
            if (r.found) root.scrobble(r)
            if (r.found) SongState.heard = { channel: root.channel, title: r.title, artist: r.artist, cover: r.cover || "" }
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
                else if (line === "silent") { retry.stop(); root.put("", "", ""); SongState.heard = null }
            }
        }
    }
    function restartAuto() { SongState.heard = null; retry.stop(); autoRec.stop(); watcher.running = false; Qt.callLater(sync) }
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
        hoverable: true
        open: SongState.open
        onDismissed: SongState.open = false
        onPinRequested: SongState.open = true
        padding: Theme.l
        implicitWidth: 320
        implicitHeight: col.implicitHeight + 2 * padding

        // the hover card: the song and the two ways to listen; pinned adds automatic and the history
        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: Theme.s
            // a scan of this panel, else the song the bar shows
            readonly property bool own: rec.busy || !!root.result || SongState.title === ""
            PanelLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                text: !col.own ? SongState.title : rec.busy ? "listening…" : !root.result ? "What song is this?"
                    : root.result.found ? root.result.title : root.result.error ? "failed: " + root.result.error : "no match"
                color: Theme.bright; font.bold: true; font.pixelSize: Theme.fontSize + 2
            }
            PanelLabel {
                Layout.fillWidth: true
                wrapMode: Text.Wrap
                visible: text !== ""
                text: !col.own ? SongState.artist : !root.result || !root.result.found || rec.busy ? ""
                    : root.result.artist + (root.result.number ? "  ·  Top 2000 #" + root.result.number : "")
                color: Theme.dim
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: Theme.xs
                spacing: Theme.s
                Repeater {
                    model: [{ label: "this computer", source: "speakers", icon: Icons.speaker }, { label: "microphone", source: "mic", icon: Icons.mic }]
                    delegate: Btn {
                        required property var modelData
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                        padding: Theme.s
                        text: modelData.label
                        icon: modelData.icon
                        // dimmed rather than disabled while listening: disabling would drop the keyboard focus
                        opacity: rec.busy ? 0.45 : 1
                        onClicked: root.listen(modelData.source)
                    }
                }
            }
            Rectangle { visible: win.pinned; Layout.fillWidth: true; Layout.topMargin: Theme.xs; implicitHeight: 1; color: Theme.line }
            Switch {
                visible: win.pinned
                Layout.fillWidth: true
                text: "Automatic"
                checked: saved.auto
                onToggled: root.setAuto(!saved.auto)
            }
            PanelLabel {
                visible: win.pinned && text !== ""
                Layout.fillWidth: true
                text: !saved.auto ? "" : autoRec.busy ? "listening…" : root.own ? "from " + root.own.identity : ""
                color: Theme.dim
            }
            // the only channel automatic may listen to
            RowLayout {
                visible: win.pinned
                Layout.fillWidth: true
                spacing: Theme.m
                PanelLabel { Layout.fillWidth: true; text: "Listens to" }
                Dropdown {
                    Layout.preferredWidth: 180
                    items: root.channels.map(c => ({ id: c[0], text: c[1] }))
                    current: root.channel
                    label: root.channel === "" ? "choose" : ""
                    onPicked: id => saved.channel = id
                }
            }
            Rectangle { visible: win.pinned; Layout.fillWidth: true; Layout.topMargin: Theme.xs; implicitHeight: 1; color: Theme.line }
            PanelLabel {
                visible: win.pinned
                text: "History"
                color: Theme.bright; font.bold: true
            }
            Segmented {
                visible: win.pinned
                Layout.fillWidth: true
                fill: true
                model: [{ id: "", text: "all" }, { id: "auto", text: "automatic" }, { id: "manual", text: "manual" }]
                current: root.filter
                onPicked: id => root.filter = id
            }
            PanelLabel {
                visible: win.pinned && root.listed.length === 0
                text: "nothing yet"
                color: Theme.dim
            }
            ListView {
                id: history
                Layout.fillWidth: true
                implicitHeight: Math.min(contentHeight, 260)
                visible: win.pinned && root.listed.length > 0
                clip: true
                spacing: Theme.s
                boundsBehavior: Flickable.StopAtBounds
                model: root.listed
                // the arrows scroll it; at either end they move on to the next control
                activeFocusOnTab: contentHeight > height
                keyNavigationEnabled: false
                Keys.onPressed: e => {
                    const d = e.key === Qt.Key_Down || e.key === Qt.Key_PageDown ? 1
                        : e.key === Qt.Key_Up || e.key === Qt.Key_PageUp ? -1 : 0
                    if (d === 0 || (d > 0 ? atYEnd : atYBeginning)) return
                    const step = e.key === Qt.Key_PageDown || e.key === Qt.Key_PageUp ? height : Theme.control
                    contentY = Math.max(originY, Math.min(originY + contentHeight - height, contentY + d * step))
                    e.accepted = true
                }
                FocusRing { parent: history; target: history }
                delegate: RowLayout {
                    required property var modelData
                    width: ListView.view.width
                    spacing: Theme.s
                    Item {
                        implicitWidth: 28; implicitHeight: 28
                        Icon { anchors.centerIn: parent; path: Icons.note; visible: art.status !== Image.Ready; color: Theme.dim }
                        Image { id: art; anchors.fill: parent; source: modelData.cover; sourceSize: Qt.size(56, 56); fillMode: Image.PreserveAspectCrop }
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 0
                        PanelLabel {
                            Layout.fillWidth: true
                            text: modelData.title
                            color: Theme.bright
                        }
                        PanelLabel {
                            Layout.fillWidth: true
                            text: modelData.artist + (modelData.number ? "  ·  #" + modelData.number : "")
                            color: Theme.dim; font.pixelSize: Theme.fontSmall
                        }
                    }
                    PanelLabel {
                        text: root.when(modelData.time) + (modelData.how === "auto" ? "  auto" : "")
                        color: Theme.dim; font.pixelSize: Theme.fontSmall
                    }
                }
            }
        }
    }
}
