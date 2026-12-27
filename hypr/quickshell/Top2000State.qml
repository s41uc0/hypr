pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// NPO Radio 2 Top 2000: the song on air and its number (recognised from the stream),
// and a native player (mpv on the radio stream) that the bar item toggles with a click.
Item {
    id: root
    property string artist: ""
    property string title: ""
    property string number: ""
    property bool playing: false
    property bool video: false    // watch (mpv window with the visual radio) instead of audio only
    property bool open: false
    property real anchorX: -1      // centre of the bar item that opened the panel (-1: not known, use the right edge)
    property string show: ""      // DJ / programme on air
    property string showTime: ""
    property var slots: []        // on air and next: [{time, who, now}]
    // the bar item is shown from 24 December until 01:00 on 1 January, hidden the rest of the year
    readonly property bool season: (clock.date.getMonth() === 11 && clock.date.getDate() >= 24) || (clock.date.getMonth() === 0 && clock.date.getDate() === 1 && clock.date.getHours() < 1)
    SystemClock { id: clock; precision: SystemClock.Minutes }

    function hhmm(v) { const d = new Date(v); return isNaN(d) ? "" : Qt.formatTime(d, "HH:mm") }

    // Last.fm scrobbling (lastfm.sh; one time setup: run `quickshell/lastfm.sh auth`): "now playing" when a song starts
    // while the player runs, a scrobble once it has been listened to for 45s (or the player starts mid-song and stays on)
    property string scrobbled: ""
    property real songStart: 0
    function lastfm(args) { Quickshell.execDetached(["sh", Quickshell.shellPath("lastfm.sh")].concat(args)) }
    function songKey() { return artist + "\u0000" + title }
    onTitleChanged: { songStart = Math.floor(Date.now() / 1000); if (playing) nowPlaying() }
    // the stream is listened to in season (and while it plays), so the number is current also when the player is off
    onActiveChanged: {
        if (active) song.listen()
        else { again.stop(); song.stop(); misses = 0; artist = title = number = "" }
    }
    Component.onCompleted: if (active) song.listen()
    onPlayingChanged: {
        if (playing) nowPlaying()
        else { listenStart = 0; listenKey = "" }
    }
    function nowPlaying() { if (artist !== "" && title !== "") lastfm(["now", artist, title]) }
    Timer {
        interval: 5000; running: root.playing; repeat: true
        onTriggered: {
            const k = root.songKey()
            if (root.artist === "" || root.title === "" || root.scrobbled === k) return
            if (!root.listenStart || root.listenKey !== k) { root.listenKey = k; root.listenStart = Date.now(); return }
            if (Date.now() - root.listenStart >= 45000) {
                root.scrobbled = k
                root.lastfm(["scrobble", root.artist, root.title, String(Math.floor(root.listenStart / 1000))])
            }
        }
    }
    property string listenKey: ""
    property real listenStart: 0

    function toggle() { playing = !playing; if (!playing) video = false }
    function toggleVideo() { video = !video; if (video) playing = true }

    // the song comes from listening to the stream ourselves (song.py), not from NPO's track feed, which can freeze.
    // It says how much of the song is left, so the next listen is just after that; at most 150s ahead, as the radio
    // cuts songs short, and every 30s while nothing is recognised (talk, news)
    property int misses: 0
    SongRecognizer {
        id: song
        source: "https://icecast.omroep.nl/radio2-bb-mp3"
        onDone: r => {
            if (!root.active) return
            if (r.found) {
                root.misses = 0
                root.artist = r.artist; root.title = r.title; root.number = r.number
                again.interval = 1000 * Math.max(20, Math.min(150, r.duration ? r.left + 8 : 60))
            } else {
                if (++root.misses >= 6) root.artist = root.title = root.number = ""
                again.interval = 30000
            }
            if (root.active) again.restart()
        }
    }
    Timer { id: again; onTriggered: song.listen() }
    Process {
        id: fetchShow
        command: ["curl", "-s", "-m", "8", "https://www.nporadio2.nl/api/broadcasts"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    const list = Array.isArray(j) ? j : (j.data || j.broadcasts || [])
                    const now = Date.now()
                    const end = x => Date.parse(x.stopdatetime || x.enddatetime)
                    const sorted = list.slice().sort((x, y) => Date.parse(x.startdatetime) - Date.parse(y.startdatetime))
                    const cur = sorted.findIndex(x => Date.parse(x.startdatetime) <= now && now < end(x))
                    const from = cur >= 0 ? cur : sorted.findIndex(x => Date.parse(x.startdatetime) > now)
                    if (from < 0) return
                    const who = x => String(Array.isArray(x.presenters) ? x.presenters.map(p => p.name || p).join(", ") : (x.presenters || x.presenter || x.title || "")).trim()
                    const span = x => root.hhmm(x.startdatetime) + " – " + root.hhmm(x.stopdatetime || x.enddatetime)
                    root.slots = sorted.slice(from, from + 5).map((x, i) => ({ time: span(x), who: who(x), now: cur >= 0 && i === 0 }))
                    root.show = cur >= 0 ? who(sorted[cur]) : ""
                    root.showTime = cur >= 0 ? span(sorted[cur]) : ""
                } catch (e) {}
            }
        }
    }
    // the DJ slots are only polled while there is something to show them in: in season, or while the player runs
    readonly property bool active: season || playing
    Timer {
        interval: 60000; running: root.active; repeat: true; triggeredOnStart: true
        onTriggered: fetchShow.running = true
    }
    onOpenChanged: if (open) fetchShow.running = true

    // audio only, or the visual radio in its own window; closing the window falls back to audio
    Process {
        id: player
        running: root.playing && !root.video
        // measured (EBU R128): the icecast stream is -12.5 LUFS, the video stream's audio -19.3; both are brought to -16
        command: ["mpv", "--no-video", "--really-quiet", "--title=top2000", "--af=lavfi=[volume=-3.5dB]", "https://icecast.omroep.nl/radio2-bb-mp3"]
        onRunningChanged: if (!running && !root.video) root.playing = false
    }
    Process {
        id: videoPlayer
        running: root.playing && root.video
        // the stream link is signed and expires: ask for a new one at every start
        command: ["sh", "-c", "url=$(sh \"$1\") && exec mpv --really-quiet --wayland-app-id=top2000-video --title=top2000-video --autofit=640x360 --af=lavfi=[volume=3.3dB,alimiter=limit=0.95] \"$url\"",
                  "sh", Quickshell.shellPath("top2000-stream.sh")]
        onRunningChanged: if (!running && root.video) root.video = false   // window closed (or no link): audio takes over
    }
}
