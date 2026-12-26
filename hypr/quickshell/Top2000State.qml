pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// NPO Radio 2 Top 2000: the song on air and its number (polled from nporadio2.nl/api/tracks),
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

    // the list position, wherever the feed keeps it: any key like position / rank / nummer / top2000, also nested
    function find(o, depth) {
        for (const k in o) {
            const v = o[k]
            if (/position|rank|nummer|number|^nr$|top.?2000/i.test(k) && (typeof v === "number" || /^\d+$/.test(String(v)))) return String(v)
        }
        if (depth < 2) for (const k in o) {
            if (o[k] && typeof o[k] === "object") { const r = find(o[k], depth + 1); if (r !== "") return r }
        }
        return ""
    }

    // Last.fm scrobbling (lastfm.sh; one time setup: run `quickshell/lastfm.sh auth`): "now playing" when a song starts
    // while the player runs, a scrobble once it has been listened to for 45s (or the player starts mid-song and stays on)
    property string scrobbled: ""
    property real songStart: 0
    function lastfm(args) { Quickshell.execDetached(["sh", Quickshell.shellPath("lastfm.sh")].concat(args)) }
    function songKey() { return artist + "\u0000" + title }
    onTitleChanged: { songStart = Math.floor(Date.now() / 1000); if (playing) nowPlaying() }
    onPlayingChanged: { if (playing) nowPlaying(); else { listenStart = 0; listenKey = "" } }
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

    function pick(o, keys) {
        for (const k of keys) if (o[k] !== undefined && o[k] !== null && o[k] !== "") return String(o[k])
        return ""
    }

    Process {
        id: fetch
        command: ["curl", "-s", "-m", "8", "https://www.nporadio2.nl/api/tracks"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const j = JSON.parse(text)
                    let list = Array.isArray(j) ? j : (j.data || j.tracks || [])
                    if (!list.length) return
                    list = list.slice().sort((a, b) => String(b.startdatetime || "").localeCompare(String(a.startdatetime || "")))
                    const t = list[0]
                    // NPO's feed can freeze for an hour: a song that ended long ago is not the one on air
                    const left = Date.parse(t.enddatetime) - Date.now()
                    // next look 10s before this song ends, then every 10s until the next one shows up; a frozen feed once a minute
                    poll.interval = left < -15 * 60000 ? 60000 : left > 20000 ? left - 10000 : 10000
                    if (left < -15 * 60000) { root.artist = root.title = root.number = ""; return }
                    root.artist = root.pick(t, ["artist", "artistName"])
                    // the feed puts the list position in the title: "#1684: Nightporter (Albumversie)"
                    const title = root.pick(t, ["title", "name"])
                    const m = /^#(\d+):\s*(.*)$/.exec(title)
                    root.title = m ? m[2] : title
                    root.number = m ? m[1] : root.find(t, 0)
                } catch (e) { poll.interval = 15000 }
            }
        }
    }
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
    // only poll while there is something to show it in: in season, or while the player runs
    readonly property bool active: season || playing
    onActiveChanged: if (active) fetch.running = true
    Component.onCompleted: if (active) fetch.running = true
    // no triggeredOnStart: every change of the interval would fire it again at once
    Timer {
        id: poll
        interval: 15000; running: root.active; repeat: true
        onTriggered: fetch.running = true
    }
    Timer {
        interval: 60000; running: root.active; repeat: true; triggeredOnStart: true
        onTriggered: fetchShow.running = true
    }
    onOpenChanged: if (open) { fetch.running = true; fetchShow.running = true }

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
