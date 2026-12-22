pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Tasks reported with `hypr-progress` (builds, downloads ...) and the open state of ProgressPanel.qml.
// The CLI keeps one json file per task in $XDG_RUNTIME_DIR/hypr-progress; inotify says when to read them again.
Scope {
    id: root
    property bool panelOpen: false
    property var tasks: []
    property real now: Date.now() / 1000
    property string flash: ""   // "done" or "failed" for a few seconds after a task finishes

    readonly property var running: tasks.filter(t => t.state === "running")
    readonly property int activeCount: running.length
    // mean of the running tasks that know their percentage; -1 when none does
    readonly property real overallPct: {
        const p = running.filter(t => t.pct !== null && t.pct !== undefined)
        return p.length ? p.reduce((s, t) => s + t.pct, 0) / p.length : -1
    }

    function eta(t) { return t.eta === null || t.eta === undefined ? -1 : Math.max(0, t.eta - (now - t.updated)) }
    function elapsed(t) { return Math.max(0, (t.state === "running" ? now : t.finished) - t.started) }

    function dur(s) {
        if (s < 0) return "-"
        s = Math.round(s)
        const h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), x = s % 60
        return h > 0 ? h + "h" + (m < 10 ? "0" : "") + m + "m" : m > 0 ? m + "m" + (x < 10 ? "0" : "") + x + "s" : x + "s"
    }
    function size(v) {
        const u = ["B", "kB", "MB", "GB", "TB"]
        let i = 0
        while (v >= 1000 && i < u.length - 1) { v /= 1000; i++ }
        return (v >= 100 || i === 0 ? v.toFixed(0) : v.toFixed(1)) + " " + u[i]
    }
    function rate(t) {
        if (t.rate === null || t.rate === undefined) return ""
        return (t.unit === "B" ? size(t.rate) : t.rate.toFixed(t.rate >= 10 ? 0 : 1) + " " + (t.unit || "units")) + "/s"
    }
    // "412 MB / 1.2 GB" or "34 / 120 items"; empty when the task has no counts
    function amount(t) {
        if (t.done === null || t.done === undefined || t.total === null || t.total === undefined) return ""
        return t.unit === "B" ? size(t.done) + " / " + size(t.total) : Math.round(t.done) + " / " + Math.round(t.total) + (t.unit ? " " + t.unit : "")
    }
    function remove(id) { Quickshell.execDetached(["hypr-progress", "rm", id]) }

    function reload() { lister.running = true }

    Process {
        id: lister
        command: ["hypr-progress", "list", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let l
                try { l = JSON.parse(text) } catch (e) { return }
                const was = {}
                for (const t of root.tasks) was[t.id] = t.state
                let f = ""
                for (const t of l) if (was[t.id] === "running" && t.state !== "running") f = f === "failed" || t.state === "failed" ? "failed" : "done"
                root.now = Date.now() / 1000
                root.tasks = l
                if (f !== "") { root.flash = f; flashEnd.restart() }
            }
        }
    }

    // the bar item flashes green or red for a few seconds
    Timer { id: flashEnd; interval: 4000; onTriggered: root.flash = "" }

    // inotify on the task directory; the burst of events of one write is read once
    Timer { id: soon; interval: 120; onTriggered: root.reload() }
    Process {
        running: true
        command: ["sh", "-c", "d=\"${XDG_RUNTIME_DIR:-/tmp}/hypr-progress\"; mkdir -p \"$d\"; exec inotifywait -m -q -e close_write,moved_to,delete \"$d\""]
        stdout: SplitParser { onRead: soon.restart() }
        // inotifywait missing or gone: the poll below still works
    }

    // expired tasks vanish when `list` runs, so ask now and then even when nothing changed
    Timer { interval: 5000; running: true; repeat: true; triggeredOnStart: true; onTriggered: root.reload() }
    // ETA and elapsed time count on between updates
    Timer { interval: 1000; running: root.tasks.length > 0; repeat: true; onTriggered: root.now = Date.now() / 1000 }
}
