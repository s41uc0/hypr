pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Claude Code permission requests waiting for an answer, and the auto-approve mode.
// approve-hook.py keeps them in $XDG_RUNTIME_DIR/hypr-approve and tells us over IPC when they change.
// Auto mode lives only here (and in shell.json, which carries our pid): a restart switches it off.
Scope {
    id: root
    readonly property string script: Quickshell.shellDir + "/approve-hook.py"
    readonly property string dir: Quickshell.env("XDG_RUNTIME_DIR") + "/hypr-approve"

    property bool auto: false
    property var requests: []          // oldest first
    property var status: []            // auto mode: one entry per session, most recent first
    property string selected: ""
    property bool focused: false       // the card has the keyboard
    property var answered: ({})
    property real changedAt: 0
    property real now: Date.now() / 1000
    property bool ready: false
    property int cardHeight: 0         // room the card takes, for the notification popups

    readonly property int index: {
        const i = requests.findIndex(r => r.id === selected)
        return i < 0 ? 0 : i
    }
    readonly property var current: requests.length > 0 ? requests[index] : null
    readonly property string currentId: current ? current.id : ""
    // the request on show changed: a key pressed at that moment was meant for the previous one
    onCurrentIdChanged: { changedAt = Date.now(); if (currentId === "") focused = false }

    function answer(decision) {
        if (!current || Date.now() - changedAt < 350) return
        const id = current.id, next = requests[index + 1]
        answered[id] = true
        selected = next ? next.id : ""
        requests = requests.filter(r => r.id !== id)
        focused = requests.length > 0
        Quickshell.execDetached(["python3", "-I", script, "answer", id, decision])
    }
    function move(step) {
        if (requests.length < 2) return
        selected = requests[(index + step + requests.length) % requests.length].id
    }
    function setAuto(on) {
        if (!ready || on === auto) return
        auto = on
        focused = false
        status = []
        Quickshell.execDetached(["python3", "-I", script, "auto", on ? "on" : "off"])
        beat()
        reload()
    }

    property bool again: false
    function reload() {
        if (lister.running) again = true
        else lister.running = true
    }

    Process {
        id: lister
        command: ["python3", "-I", root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                let l
                try { l = JSON.parse(text) } catch (e) { return }
                root.now = Date.now() / 1000
                // in auto mode the hooks answer by themselves
                root.requests = root.auto ? [] : l.requests.filter(r => !root.answered[r.id])
                root.status = l.status
            }
        }
        onExited: if (root.again) { root.again = false; running = true }
    }

    function beat() {
        shellFile.setText(JSON.stringify({ pid: Quickshell.processId, beat: Date.now() / 1000, auto: auto }))
    }
    FileView { id: shellFile; path: root.ready ? root.dir + "/shell.json" : ""; preload: false; printErrors: false }

    Process {
        running: true
        command: ["python3", "-I", root.script, "init"]
        onExited: code => { if (code === 0) { root.ready = true; root.beat(); root.reload() } }
    }
    Timer { interval: 2000; running: root.ready; repeat: true; onTriggered: root.beat() }
    // notices requests that went away without a word, and counts the ages on in auto mode
    Timer { interval: 500; running: root.auto || root.requests.length > 0; repeat: true; onTriggered: root.reload() }
}
