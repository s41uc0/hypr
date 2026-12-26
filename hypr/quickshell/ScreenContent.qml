pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

// How many windows each workspace has (hyprctl clients), so the bar can tell an empty screen from
// one with something on it. Special workspaces (scratchpad) are not counted.
Scope {
    id: root
    // workspace id -> number of windows
    property var counts: ({})
    function windowsOn(id) { return counts[id] || 0 }

    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (/window|workspace|monitor|fullscreen/.test(e.name)) refresh.restart()
        }
    }
    Timer { id: refresh; interval: 150; onTriggered: query.running = true }

    Process {
        id: query
        command: ["hyprctl", "clients", "-j"]
        running: true
        stdout: StdioCollector {
            onStreamFinished: {
                let list = []
                try { list = JSON.parse(text) } catch (e) { return }
                const next = {}
                for (const c of list) {
                    if (!c.mapped || c.workspace.id < 1) continue
                    next[c.workspace.id] = (next[c.workspace.id] || 0) + 1
                }
                root.counts = next
            }
        }
    }
}
