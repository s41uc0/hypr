import Quickshell
import Quickshell.Wayland
import Quickshell.Hyprland
import QtQuick
import QtQuick.Shapes

// The bar's background, live: the output is streamed (ScreencopyView), the 4px strip right under
// the bar is cropped out and shrunk to N colours on the GPU, stretched over the bar and darkened
// from the top so the bar text stays readable. Nothing is read back to the CPU, so it follows
// window animations and workspace gestures frame by frame.
Item {
    id: root
    required property var output          // the ShellScreen this bar is on

    // DisplayLink screens (evdi, DVI-I-*) come and go while the dock negotiates, and Quickshell 0.3.2
    // segfaults capturing a screen that is still being created: a screen is only captured once it
    // has been there for a moment
    property bool settled: false
    Timer { running: true; interval: 4000; onTriggered: root.settled = true }

    // virtual screens (HEADLESS-*, cast-window) are never captured: they are removed by the cast and by
    // hyprctl without releasing first, which is that same segfault
    readonly property bool virtual: /^(HEADLESS-|cast-window$)/.test(output.name)
    readonly property bool dynamic: BarColors.dynamicBar && settled && !virtual && !DisplayState.releasing.includes(output.name)
    readonly property int stops: 128      // colours across the bar (10 px each: sharp edges between windows stay sharp)

    // Something on the screen: the workspace this screen shows has windows. Then the bar joins the window
    // below it (the colour strip and the darkening); on an empty workspace there is nothing to join, so the
    // bar is only a translucent tint over the wallpaper.
    readonly property var mon: Hyprland.monitorFor(output)
    readonly property int wsId: mon && mon.activeWorkspace ? mon.activeWorkspace.id : -1
    readonly property bool covered: ScreenContent.windowsOn(wsId) > 0
    property real blend: covered ? 1 : 0
    Behavior on blend { NumberAnimation { duration: 250 } }

    Rectangle {
        anchors.fill: parent
        color: Theme.bg
        // solid when the bar is flat (dynamic bar off) or joins a window, translucent over an empty screen
        opacity: root.dynamic ? 0.4 + 0.6 * root.blend : 1
    }

    // the whole output, only here to be cropped (it is stretched to the screen's logical size)
    ScreencopyView {
        id: shot
        captureSource: root.dynamic ? root.output : null
        live: true
        width: root.output.width
        height: root.output.height
    }

    // NOTE: Quickshell 0.3.2 segfaults in ~IccScreencopyContext when the shell shuts down while
    // this is capturing (hypr-apply, logout). Releasing the capture first (captureSource = null in
    // Component.onDestruction) crashes the same way, so there is no workaround; it restarts itself.

    // the strip below the bar, GPU-averaged down to `stops` x 1 pixels (mipmaps) and filtered
    // linearly when stretched, which is the smoothing along the bar. Shown as it is: its bottom
    // row is the colour of the window's top row, so the bar joins the window without an edge.
    ShaderEffectSource {
        id: strip
        anchors.fill: parent
        visible: root.dynamic && shot.hasContent && root.blend > 0
        opacity: root.blend
        sourceItem: shot
        hideSource: true
        sourceRect: Qt.rect(0, Theme.barHeight, shot.width, 4)
        textureSize: Qt.size(root.stops, 1)
        mipmap: true
        smooth: true
    }

    // Darkening: an ellipse centred on the top middle of the bar, so each column is darker there
    // (about 40% of its own colour is left, under the clock) and its plain colour towards the left
    // and right ends and at the bottom, where the bar meets the window. The alpha follows
    // 0.6 * (1 - r)^2: it also stops changing at r = 1, because a straight ramp ends in a visible
    // kink even when the colours match exactly. The circle (radius 50, drawn in a 100x50 box) is
    // stretched to the bar: `reach` times half the width wide, the bar's height tall.
    Item {
        id: dark
        anchors.fill: parent
        clip: true
        visible: root.dynamic && shot.hasContent && root.blend > 0
        opacity: root.blend

        // a small dot under the clock; while sound plays (hypr-spectro is showing its picture) it
        // opens up over the whole bar, which the spectrogram then comes out of
        property real reach: SpectrumState.on ? 2.4 : 0.16
        Behavior on reach { NumberAnimation { duration: 700; easing.type: Easing.InOutCubic } }

        Shape {
            x: root.width * (0.5 - dark.reach)
            width: 100
            height: 50
            transform: Scale { xScale: root.width * dark.reach / 50; yScale: root.height / 50 }

            ShapePath {
                strokeWidth: -1
                fillGradient: RadialGradient {
                    centerX: 50; centerY: 0; centerRadius: 50
                    focalX: 50; focalY: 0
                    GradientStop { position: 0.0; color: "#99000000" }
                    GradientStop { position: 0.2; color: "#62000000" }
                    GradientStop { position: 0.4; color: "#37000000" }
                    GradientStop { position: 0.6; color: "#18000000" }
                    GradientStop { position: 0.8; color: "#06000000" }
                    GradientStop { position: 1.0; color: "#00000000" }
                }
                startX: 0; startY: 0
                PathLine { x: 100; y: 0 }
                PathLine { x: 100; y: 50 }
                PathLine { x: 0; y: 50 }
                PathLine { x: 0; y: 0 }
            }
        }
    }
}
