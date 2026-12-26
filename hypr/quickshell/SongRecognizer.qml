import Quickshell
import Quickshell.Io
import QtQuick

// What song is this? song.py behind a QML face: set `source` ("speakers", "mic", "sink:NODE" or a stream URL), call
// listen(), and `done` fires about 13s later with its JSON ({found, artist, title, number, left, ...}).
Item {
    id: root
    property string source: "speakers"
    readonly property bool busy: proc.running
    signal done(var result)
    function listen() { if (!proc.running) proc.running = true }
    function stop() { proc.running = false }
    Process {
        id: proc
        command: ["python3", Quickshell.shellPath("song.py"), root.source]
        stdout: StdioCollector {
            onStreamFinished: {
                if (text === "") return    // stopped
                try { root.done(JSON.parse(text)) } catch (e) { root.done({ found: false, error: "no answer" }) }
            }
        }
    }
}
