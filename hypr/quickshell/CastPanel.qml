import Quickshell
import Quickshell.Io
import QtQuick

// The cast panel under the bar (SUPER+C, or the bar icon): what is casting, what to send and where to
// (CastSection.qml). Hovering the bar icon while casting shows just that, with Stop.
// `qs ipc call cast toggle|stop|start`.
Scope {
    IpcHandler {
        target: "cast"
        function toggle(): void { CastState.toggle() }
        function activeWindow(): void { CastState.showActiveWindow() }
        function stop(): void { CastState.stop() }
        // what the channel buttons do: the running cast moves to another channel ("" is the system output)
        function here(src: string): void { CastState.castHere(src) }
        // the two toggles of the receiver page (remembered)
        function spectro(on: bool): void { CastState.spectro = on }
        function metadata(on: bool): void { CastState.metadata = on }
        // for testing: cast.start("BRAVIA 3", "audio:") with a mode as the panel makes it
        function start(name: string, mode: string): string {
            const d = CastState.devices.find(x => x.name === name && x.kind === "chromecast") || CastState.devices.find(x => x.name === name)
            if (!d) return "no such device (open the panel to scan)"
            const m = mode.split(":"); CastState.mode = m[0]; CastState.source = m.slice(1).join(":")
            CastState.start(d); return "started"
        }
        function status(): string { return "spectrogram " + (CastState.spectro ? "on" : "off") + ", now playing " + (CastState.metadata ? "on" : "off") + " | " + CastState.mode + ":" + CastState.source + " | " + (CastState.casting ? (CastState.connecting ? "connecting to " : "casting to ") + CastState.castName : "idle") + (CastState.status ? " | " + CastState.status : "") }
    }

    Panel {
        id: win
        anchorName: "cast"
        open: CastState.panelOpen
        hoverable: CastState.casting
        onPinRequested: CastState.panelOpen = true
        onDismissed: CastState.panelOpen = false
        onOpened: { if (CastState.mode === "window") CastState.listWindows(); section.focusFirst() }
        padding: Theme.m
        implicitWidth: 360
        implicitHeight: Math.min(640, section.implicitHeight + 2 * padding)

        Flickable {
            anchors.fill: parent
            contentHeight: section.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            CastSection {
                id: section
                width: parent.width
                card: !win.pinned
            }
        }
    }
}
