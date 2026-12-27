import Quickshell
import Quickshell.Io
import QtQuick

// A program that runs while `want`, kept apart from the shell (keep.py): a restart leaves it running, and
// setting `want` again picks it up. `gone` when it ended by itself.
Process {
    id: root
    property string name
    property var cmd: []
    property bool want: false
    property bool stopping: false
    signal gone()
    stdinEnabled: true
    command: ["python3", Quickshell.shellPath("keep.py"), "attach", name, "--"].concat(cmd)
    function apply() {
        if (want && !running) running = true
        else if (!want && running && !stopping) { stopping = true; write("#stop\n") }
    }
    onWantChanged: apply()
    Component.onCompleted: apply()
    onRunningChanged: {
        if (running) return
        if (stopping) { stopping = false; if (want) Qt.callLater(apply) }
        else if (want) gone()
    }
}
