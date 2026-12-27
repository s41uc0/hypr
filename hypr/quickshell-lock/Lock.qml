import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtMultimedia
import Quickshell.Services.Pam
import QtQuick

// Lock screen (SUPER+L): the movie "Logistics" plays full screen, muted, from where it
// stopped last time, with the time top right. Needs QtMultimedia in the Quickshell build.
// The film is a 107-part playlist; lock-stream.sh keeps 3-minute chunks around the saved
// position in ~/.cache/hypr-lock and describes the parts in timeline.tsv. The position
// file holds seconds into the whole film, and the bar along the top shows the whole film.
// `qs ipc call lock lock` locks; the password goes through PAM ("login" service).
Scope {
    id: root
    readonly property string cacheDir: (Quickshell.env("XDG_CACHE_HOME") || Quickshell.env("HOME") + "/.cache") + "/hypr-lock"
    readonly property string posFile: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/hypr-lock/position"
    readonly property int chunkSecs: 180   // same as lock-stream.sh
    property var parts: []           // [{ secs, offset }] per playlist part, from timeline.tsv
    property int total: 0            // seconds, the whole film
    property int chunkStart: 0       // ms into the film where the playing chunk starts
    property int chunkLen: 0         // ms, nominal length of the playing chunk
    property string chunkSource: ""
    property int resume: 0           // ms into the chunk where playback starts
    property int pos: 0              // ms into the whole film, kept up to date while locked
    property string status: ""
    property bool failed: false
    property bool checking: false
    property var days: ({})          // "yyyy-MM-dd" -> seconds of film played that day, from the history file
    property int lastTick: -1        // film position at the previous tick, to tell whether it is playing
    readonly property string histFile: (Quickshell.env("XDG_STATE_HOME") || Quickshell.env("HOME") + "/.local/state") + "/hypr-lock/history"
    readonly property string today: Qt.formatDate(time.date, "yyyy-MM-dd")
    // average seconds played per day over the days that have history; 0 when unknown
    readonly property real perDay: {
        const v = Object.values(root.days)
        return v.length ? v.reduce((a, b) => a + b, 0) / v.length : 0
    }
    // best guess of when the film is done: what is left, at the usual amount per day
    // capped at 10 years until there are a week of days to average over
    readonly property var eta: {
        if (root.total <= 0) return null
        const cap = time.date.getTime() + 10 * 365.25 * 86400000
        const guess = root.perDay > 0 ? time.date.getTime() + (root.total - root.pos / 1000) / root.perDay * 86400000 : cap
        return new Date(Object.keys(root.days).length < 7 ? Math.min(guess, cap) : guess)
    }

    // spacing scale, base 16 px, each step x1.618 (golden-spacing)
    readonly property int sp2xs: 4
    readonly property int spXs: 6
    readonly property int spSm: 10
    readonly property int spMd: 16
    readonly property int spLg: 26
    readonly property int spXl: 42
    readonly property int sp2xl: 68
    // time and date get their own faces; the rest of the shell stays on Theme.font
    readonly property string timeFont: "Adwaita Sans"
    readonly property string dateFont: "Liberation Serif"
    readonly property string noteFont: "JetBrainsMono Nerd Font"

    IpcHandler {
        target: "lock"
        function lock(): void {
            if (sessionLock.locked) return
            root.status = ""; root.failed = false; root.checking = false
            saved.reload()
            root.pos = (parseInt(saved.text()) || 0) * 1000
            root.readTimeline()
            root.readHistory()
            root.lastTick = -1
            root.play(root.pos)
            sessionLock.locked = true
            pam.start()
        }
    }

    // keeps the cache filled; it exits by itself when this shell goes away
    Process {
        id: stream
        command: [Quickshell.shellDir + "/lock-stream.sh"]
        running: true
        stderr: SplitParser { onRead: data => console.warn("lock-stream:", data) }
        onExited: (code, status) => { console.warn("lock-stream exited", code, status); restream.restart() }
    }

    // the downloader died: start it again, otherwise the film runs out of chunks and stops
    Timer {
        id: restream
        interval: 30000
        onTriggered: stream.running = true
    }

    // the film stands still while locked (stalled or broken chunk): look again
    Timer {
        interval: 15000
        repeat: true
        running: sessionLock.locked
        property int seen: -1
        onTriggered: {
            if (root.pos === seen && !retry.running) root.wait()
            seen = root.pos
        }
    }

    FileView {
        id: timeline
        path: root.cacheDir + "/timeline.tsv"
        blockLoading: true
    }

    function readTimeline(): void {
        timeline.reload()
        const list = []
        let sum = 0
        for (const line of timeline.text().split("\n")) {
            const f = line.split("\t")
            const secs = parseInt(f[1])
            if (secs > 0) { list.push({ secs: secs, offset: parseInt(f[2]) }); sum = parseInt(f[2]) + secs }
        }
        root.parts = list
        root.total = sum
    }

    // start playing at film position ms: the chunk that holds it, from the right spot in it
    function play(ms: int): void {
        if (root.total <= 0) { root.chunkSource = ""; retry.restart(); return }
        const s = Math.floor(ms / 1000) % root.total
        let i = root.parts.length - 1
        while (i > 0 && root.parts[i].offset > s) i--
        const c = Math.floor((s - root.parts[i].offset) / root.chunkSecs)
        const start = (root.parts[i].offset + c * root.chunkSecs) * 1000
        root.chunkLen = Math.min(root.chunkSecs, root.parts[i].secs - c * root.chunkSecs) * 1000
        root.chunkStart = start
        root.resume = s * 1000 - start
        root.pos = s * 1000
        root.chunkSource = "file://" + encodeURI(root.cacheDir + "/chunks/" + i + "-" + c + ".mp4")
    }

    // chunk done, or not downloaded yet: go on from where we are, or look again shortly
    function next(): void { root.play(root.chunkStart + root.chunkLen); root.save() }
    function wait(): void { root.chunkSource = ""; retry.restart() }

    Timer {
        id: retry
        interval: 5000
        onTriggered: { if (root.total <= 0) root.readTimeline(); root.play(root.pos) }
    }

    function save(): void {
        Quickshell.execDetached(["sh", "-c", 'mkdir -p "$(dirname "$1")" && echo "$2" > "$1" && printf "%s" "$4" > "$3"',
                                 "sh", root.posFile, String(Math.floor(root.pos / 1000)), root.histFile,
                                 Object.keys(root.days).map(d => d + " " + root.days[d] + "\n").join("")])
    }

    function readHistory(): void {
        history.reload()
        const d = {}
        for (const line of history.text().split("\n")) {
            const f = line.split(" ")
            if (f.length === 2 && parseInt(f[1]) > 0) d[f[0]] = parseInt(f[1])
        }
        root.days = d
    }

    FileView {
        id: history
        path: root.histFile
        blockLoading: true
    }

    // counts the seconds the film actually moves, per day
    Timer {
        interval: 1000
        repeat: true
        running: sessionLock.locked
        onTriggered: {
            if (root.lastTick >= 0 && root.pos !== root.lastTick) {
                const d = Object.assign({}, root.days)
                d[root.today] = (d[root.today] || 0) + 1
                root.days = d
            }
            root.lastTick = root.pos
        }
    }

    // the position survives a crash or a power cut while locked
    Timer {
        interval: 30000
        repeat: true
        running: sessionLock.locked
        onTriggered: root.save()
    }

    function submit(text: string): void {
        if (!pam.responseRequired || root.checking) return
        root.checking = true
        pam.respond(text)
    }

    function unlock(): void {
        root.save()
        retry.stop()
        root.chunkSource = ""
        sessionLock.locked = false
        pam.abort()
    }

    PamContext {
        id: pam
        config: "login"
        configDirectory: "/etc/pam.d"
        onCompleted: result => {
            root.checking = false
            if (result === PamResult.Success) {
                root.unlock()
            } else {
                root.failed = true
                root.status = "wrong password"
                failReset.restart()
                pam.start()
            }
        }
        onError: {
            root.checking = false
            root.failed = true
            root.status = "authentication error"
            failReset.restart()
            pam.start()
        }
    }

    Timer {
        id: failReset
        interval: 1800
        onTriggered: { root.failed = false; root.status = "" }
    }

    FileView {
        id: saved
        path: root.posFile
        blockLoading: true
    }

    SystemClock {
        id: time
        precision: SystemClock.Seconds
    }

    WlSessionLock {
        id: sessionLock
        locked: false

        WlSessionLockSurface {
            id: surface
            color: Theme.bg

            // the movie, a little darker so the text reads
            MediaPlayer {
                id: player
                source: root.chunkSource
                videoOutput: output
                onMediaStatusChanged: {
                    if (mediaStatus === MediaPlayer.LoadedMedia) {
                        position = root.resume
                        play()
                    } else if (mediaStatus === MediaPlayer.EndOfMedia) {
                        root.next()
                    } else if (mediaStatus === MediaPlayer.InvalidMedia) {
                        root.wait()
                    }
                }
                onPositionChanged: if (mediaStatus === MediaPlayer.BufferedMedia) root.pos = root.chunkStart + player.position
            }
            VideoOutput {
                id: output
                anchors.fill: parent
                fillMode: VideoOutput.PreserveAspectCrop
            }
            Rectangle { anchors.fill: parent; color: "#2e3440"; opacity: 0.25 }

            // shade toward the top right, where the time is
            Rectangle {
                anchors.fill: parent
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0.4; color: "transparent" }
                    GradientStop { position: 1.0; color: Qt.rgba(0.18, 0.20, 0.25, 0.55) }
                }
            }

            // time and date, top right
            Column {
                anchors { top: parent.top; right: parent.right; topMargin: root.spXl; rightMargin: root.spXl }
                spacing: root.spXs
                Text {
                    anchors.right: parent.right
                    text: Qt.formatTime(time.date, "HH:mm")
                    color: Theme.bright
                    font { family: root.timeFont; pixelSize: 68; weight: Font.ExtraLight; letterSpacing: -1 }
                }
                Text {
                    anchors.right: parent.right
                    text: Qt.formatDate(time.date, "dddd d MMMM")
                    color: Theme.text
                    opacity: 0.75
                    font { family: root.dateFont; pixelSize: 21; italic: true }
                }
                // if the film just kept playing from here, at normal speed
                Text {
                    anchors.right: parent.right
                    visible: root.total > 0
                    topPadding: root.spXs   // a separate note, so a step further from the date
                    text: "nonstop from now, the odometer would arrive on " + Qt.formatDateTime(
                        new Date(time.date.getTime() + root.total * 1000 - root.pos), "d MMMM yyyy, HH:mm")
                    color: Theme.text
                    opacity: 0.55
                    font { family: root.noteFont; pixelSize: 10 }
                }
            }

            // progress through the whole film, along the top edge
            Rectangle {
                anchors { top: parent.top; left: parent.left }
                height: 3
                width: root.total > 0 ? parent.width * Math.min(1, root.pos / (root.total * 1000)) : 0
                color: Theme.accent
            }

            // the percentage watched, under the end of the progressed part
            Text {
                visible: root.total > 0
                y: 3 + root.spXs
                x: Math.max(root.spXs, Math.min(parent.width - width - root.spXs,
                    parent.width * Math.min(1, root.pos / (root.total * 1000)) - width) - (etaText.visible ? etaText.width + root.spMd : 0))
                text: (Math.round(Math.min(1, root.pos / (root.total * 1000)) * 10000) / 100) + "%"
                color: Theme.text
                opacity: 0.75
                font { family: root.noteFont; pixelSize: 11 }
            }

            // estimated finish at your pace, right of the progress bar, from the usual playing time per day
            Text {
                id: etaText
                visible: root.eta !== null
                y: 3 + root.spXs
                anchors { right: parent.right; rightMargin: root.spXs }
                text: root.eta ? "at your pace: " + Qt.formatDate(root.eta, "d MMM yyyy") : ""
                color: Theme.text
                opacity: 0.75
                font { family: root.noteFont; pixelSize: 11 }
            }

            // password bar, bottom middle; a wrong password turns it red
            Rectangle {
                id: field
                anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: root.sp2xl }
                width: 288              // height x phi^4
                height: 42
                radius: root.spXs
                color: Qt.rgba(0.18, 0.20, 0.25, 0.6)
                border.width: 1
                border.color: root.failed ? "#bf616a" : input.text !== "" ? Theme.accent : Theme.line
                Behavior on border.color { ColorAnimation { duration: 150 } }
                // faint until you type
                opacity: input.text !== "" || root.checking || root.failed ? 1 : 0.45
                Behavior on opacity { NumberAnimation { duration: 250 } }

                SequentialAnimation {
                    id: shake
                    NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -14; duration: 50 }
                    NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 14; duration: 90 }
                    NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: -8; duration: 70 }
                    NumberAnimation { target: field; property: "anchors.horizontalCenterOffset"; to: 0; duration: 50 }
                }
                Connections {
                    target: root
                    function onFailedChanged() { if (root.failed) shake.restart() }
                }

                TextInput {
                    id: input
                    anchors { fill: parent; leftMargin: root.spMd; rightMargin: root.spMd }
                    verticalAlignment: TextInput.AlignVCenter
                    horizontalAlignment: TextInput.AlignHCenter
                    echoMode: TextInput.Password
                    color: "transparent"    // the dots below are drawn by hand
                    font { family: root.timeFont; pixelSize: 18 }
                    focus: true
                    enabled: !root.checking
                    cursorDelegate: Item {}
                    onAccepted: { root.submit(text); text = "" }
                }
                // one small dot per character, centered. a fixed pool that is shown and hidden,
                // so nothing is recreated: the dots slide over first, then the new one zooms in
                Repeater {
                    model: 64
                    Rectangle {
                        id: dot
                        readonly property int len: input.text.length
                        readonly property bool present: index < len
                        // the next dot waits in its future slot, so it only has to appear
                        readonly property int n: Math.max(len, index + 1)
                        readonly property real pitch: Math.min(12, (field.width - 2 * root.spMd) / n)
                        width: 6
                        height: 6
                        radius: 3
                        anchors.verticalCenter: parent.verticalCenter
                        x: field.width / 2 + (index - (n - 1) / 2) * pitch - width / 2
                        scale: present ? 1 : 0
                        color: root.failed ? "#bf616a" : Theme.bright
                        Behavior on x { NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
                        Behavior on color { ColorAnimation { duration: 150 } }
                        Behavior on scale {
                            SequentialAnimation {
                                PauseAnimation { duration: dot.present ? 110 : 0 }
                                NumberAnimation { duration: 160; easing.type: Easing.OutBack }
                            }
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: input.text === ""
                    text: root.checking ? "checking…" : root.status !== "" ? root.status : "password"
                    color: root.status !== "" ? "#bf616a" : Theme.dim
                    font { family: root.timeFont; pixelSize: 14 }
                }
            }
        }
    }
}
