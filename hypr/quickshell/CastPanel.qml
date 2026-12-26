import Quickshell
import Quickshell.Io
import QtQuick

// `qs ipc call cast toggle|stop|start`: the cast section lives in the display panel (CastSection.qml)
Scope {
    IpcHandler {
        target: "cast"
        function toggle(): void { CastState.openCast(); DisplayState.panelOpen = !DisplayState.panelOpen }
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
        function status(): string { return "spectrogram " + (CastState.spectro ? "on" : "off") + ", now playing " + (CastState.metadata ? "on" : "off") + " | " + CastState.mode + ":" + CastState.source + " | " + (CastState.casting ? "casting to " + CastState.castName : "idle") + (CastState.status ? " | " + CastState.status : "") }
    }
}
