import QtQuick
import ".."

// A volume: the track with a tick at 100% (it snaps there), the set `value` with its handle, what
// sounds of it (`value * gain`; the part ducking takes away is striped orange) and the live level
// below. Left and Right step, M mutes, so does the wheel; dragging sets it. The handle only shows
// `value`: bind it and apply `moved`.
Item {
    id: sl
    property real value: 0
    property real to: Theme.volumeMax
    property real gain: 1           // 1 - the ducked part
    property real peak: 0           // the peak as pipewire reports it: cube root of the amplitude
    property bool muted: false
    property real step: 0.05
    readonly property bool ducked: gain < 0.97
    signal moved(real v)
    signal muteToggled()

    function pos(v) { return Math.max(0, Math.min(1, v / to)) * width }
    function set(v) {
        v = Math.max(0, Math.min(to, v))
        if (Math.abs(v - 1) < 0.03) v = 1
        moved(v)
    }
    // a step that passes 100% stops on it
    function nudge(d) {
        const v = value + d
        if ((value < 0.995 && v > 1) || (value > 1.005 && v < 1)) moved(1)
        else set(v)
    }

    // How loud it is: the power average of the peaks over about 300 ms, in dB on a -48..0 scale, like
    // a DAW loudness meter (the peak of a 10 ms frame is about 6 dB above its rms, taken off).
    property real power: 0
    property real loud: 0
    Timer {
        interval: 33; repeat: true; running: sl.visible && (sl.power > 1e-12 || sl.peak > 0 || sl.loud > 0)
        onTriggered: {
            const amp = sl.peak * sl.peak * sl.peak
            sl.power += (amp * amp - sl.power) * 0.1
            const db = 10 * Math.log(Math.max(sl.power, 1e-12)) / Math.LN10 - 6
            sl.loud = Math.max(0, Math.min(1, (db + 48) / 48))
        }
    }

    implicitWidth: 160
    implicitHeight: Theme.control
    opacity: enabled ? 1 : 0.45
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (e.modifiers & (Qt.ShiftModifier | Qt.ControlModifier)) return
        if (e.key === Qt.Key_Left) sl.nudge(-sl.step)
        else if (e.key === Qt.Key_Right) sl.nudge(sl.step)
        else if (e.key === Qt.Key_M) sl.muteToggled()
        else return
        e.accepted = true
    }

    Item {
        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
        height: Theme.control

        Rectangle { y: 10; width: parent.width; height: 8; color: Theme.well }
        // set but not sounding
        Item {
            id: gap
            visible: sl.muted || sl.ducked
            x: sl.muted ? 0 : sl.pos(sl.value * sl.gain)
            width: Math.max(0, sl.pos(sl.value) - x)
            y: 10
            height: 8
            clip: true
            Canvas {
                id: stripes
                x: -gap.x
                width: sl.width
                height: 8
                readonly property color one: sl.muted ? Theme.setDim : Theme.change
                readonly property color two: sl.muted ? Theme.setDimAlt : Theme.changeDim
                onOneChanged: requestPaint()
                onWidthChanged: requestPaint()
                onPaint: {
                    const c = getContext("2d")
                    c.fillStyle = two
                    c.fillRect(0, 0, width, height)
                    c.strokeStyle = one
                    c.lineWidth = 3
                    for (let x = -height; x < width + height; x += 6) {
                        c.beginPath(); c.moveTo(x, height); c.lineTo(x + height * 0.5, 0); c.stroke()
                    }
                }
            }
        }
        Rectangle { y: 10; height: 8; visible: !sl.muted; width: sl.pos(sl.value * sl.gain); color: Theme.accent }
        Rectangle { visible: sl.to > 1; x: Math.round(sl.pos(1)); y: 6; width: 1; height: 16; color: Theme.border }
        Rectangle { y: 21; height: 3; visible: !sl.muted; width: sl.width * sl.loud; color: sl.loud > 0.95 ? Theme.bad : sl.loud > 0.85 ? Theme.yellow : Theme.live }
        Rectangle {
            x: sl.pos(sl.value) - 4
            y: 4
            width: 8
            height: 20
            color: mouse.containsMouse ? Theme.bright : Theme.knob
            scale: mouse.containsMouse ? 1.1 : 1
            Behavior on scale { NumberAnimation { duration: Theme.hoverMs } }
        }
    }
    FocusRing { anchors { leftMargin: -4; rightMargin: -4 } }
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        preventStealing: true
        cursorShape: Qt.PointingHandCursor
        onPressed: m => { sl.forceActiveFocus(); sl.set(m.x / width * sl.to) }
        onPositionChanged: m => { if (pressed) sl.set(m.x / width * sl.to) }
        onWheel: w => { if (w.angleDelta.y !== 0) sl.nudge(w.angleDelta.y > 0 ? sl.step : -sl.step) }
    }
}
