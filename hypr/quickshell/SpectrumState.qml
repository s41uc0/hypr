pragma Singleton
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Mpris
import QtQuick

// The spectrogram of the bar. `hypr-spectro` is a program of its own: a Wayland surface over the
// bar's background and under its text, with its own FFT and drawing. It runs for the whole
// session, and this only talks to it:
//   it prints  ready  its (still empty) surface is mapped,
//              on     sound started, its picture is showing, off  the picture has scrolled away
//   we write   listen 1 / listen 0   it only listens to the output while a media player (MPRIS)
//              is playing (listening keeps the output awake) and until its picture is gone
// Where the surface is in the stacking order depends on when it was mapped, so the bar's text
// window is created only after `ready` (Bar.qml): backdrop, then spectrogram, then text.
Scope {
    id: root

    readonly property bool wanted: BarColors.dynamicBar && (Top2000State.playing || Mpris.players.values.some(p => p.isPlaying))   // the Top 2000 player (mpv) has no MPRIS
    property bool on: false        // BarBackground opens its dark ellipse while this is true
    property bool ready: false

    // without hypr-spectro (not installed, no scale yet) the bar must still come
    Timer { interval: 2500; running: !root.ready; onTriggered: root.ready = true }

    onWantedChanged: if (proc.running) proc.write("listen " + (wanted ? 1 : 0) + "\n")

    Process {
        id: proc
        // the first screen: where the picture is drawn; --height and --scale make it pixel exact
        readonly property var screen: Quickshell.screens.length > 0 ? Quickshell.screens[0] : null
        // Hyprland knows the real (fractional) scale; Qt rounds it up to 2
        readonly property var monitor: screen ? Hyprland.monitorFor(screen) : null
        readonly property real scale: monitor && monitor.scale > 0 ? monitor.scale : 0   // 0: not known yet
        command: ["hypr-spectro", "--output", screen ? screen.name : "", "--scale", "" + scale,
                  "--height", "" + Theme.barHeight, "--seconds", "2"]
        running: scale > 0
        stdinEnabled: true
        stdout: SplitParser {
            onRead: line => {
                if (line === "ready") root.ready = true
                else if (line === "on") root.on = true
                else if (line === "off") root.on = false
            }
        }
        onStarted: write("listen " + (root.wanted ? 1 : 0) + "\n")
        onExited: code => { root.on = false; console.log("hypr-spectro exited", code) }
    }
}
