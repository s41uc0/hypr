pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Clipboard history (text only, newest first, kept while the shell runs) and the open state of ClipPanel.qml.
Scope {
    id: root
    property bool panelOpen: false
    property var items: []
    readonly property int max: 50

    function add(t) {
        if (t.trim() === "") return
        const l = items.filter(x => x !== t)
        l.unshift(t)
        items = l.slice(0, max)
    }
    function copy(t) { Quickshell.execDetached(["wl-copy", "--", t]) }
    function clear() { items = [] }

    // every new clipboard text is piped through cat and ended with an RS byte
    Process {
        running: true
        command: ["wl-paste", "--type", "text", "--watch", "sh", "-c", "cat; printf '\\036'"]
        stdout: SplitParser {
            splitMarker: "\x1e"
            onRead: data => root.add(data)
        }
    }
}
