import Quickshell
import QtQuick
import QtQuick.Effects

// small bar icon: kind = cpu | ram | temp | disk | battery | volume | mic | wifi | vpn | bluetooth
// Papirus' symbolic icons tinted with `color`; Papirus has none for ram, so that one is drawn
// level (0..1) picks the battery step or the volume waves, charging adds the bolt, muted crosses the volume
Item {
    id: root
    property string kind: "cpu"
    property color color: Theme.text
    property real level: 1
    property bool charging: false
    property bool muted: false

    opacity: 0.8

    implicitWidth: 16
    implicitHeight: 16
    width: 16
    height: 16

    readonly property string iconName: {
        if (kind === "cpu") return "cpu-symbolic"
        if (kind === "temp") return "sensors-temperature-symbolic"
        if (kind === "disk") return "drive-harddisk-symbolic"
        if (kind === "battery") {
            const step = Math.round(Math.max(0, Math.min(1, level)) * 10) * 10
            return "battery-level-" + step + (charging ? "-charging" : "") + "-symbolic"
        }
        if (kind === "volume") {
            if (muted) return "audio-volume-muted-symbolic"
            return "audio-volume-" + (level <= 0.33 ? "low" : level <= 0.66 ? "medium" : "high") + "-symbolic"
        }
        if (kind === "wifi") {
            if (level < 0) return "network-wireless-offline-symbolic"
            return "network-wireless-signal-" + (level <= 0.2 ? "none" : level <= 0.4 ? "weak" : level <= 0.6 ? "ok" : level <= 0.8 ? "good" : "excellent") + "-symbolic"
        }
        if (kind === "mic") return "audio-input-microphone-symbolic"
        if (kind === "vpn") return "network-vpn-symbolic"
        if (kind === "bluetooth") return level < 0 ? "bluetooth-disabled-symbolic" : "bluetooth-active-symbolic"
        return ""
    }

    // the symbolic svgs are one flat grey; whiten, then colorize so any theme colour comes out exact
    Image {
        id: glyph
        visible: false
        anchors.fill: parent
        sourceSize: Qt.size(32, 32)
        source: root.iconName === "" ? "" : Quickshell.iconPath(root.iconName, "application-x-executable")
    }
    MultiEffect {
        visible: root.iconName !== ""
        anchors.fill: glyph
        source: glyph
        brightness: 1
        colorization: 1
        colorizationColor: root.color
    }

    Canvas {
        id: ram
        visible: root.kind === "ram"
        anchors.fill: parent
        onVisibleChanged: requestPaint()
        Connections {
            target: root
            function onColorChanged() { ram.requestPaint() }
        }
        onPaint: {
            const c = getContext("2d")
            c.reset()
            c.strokeStyle = root.color
            c.fillStyle = root.color
            c.lineWidth = 1.5
            c.lineJoin = "round"
            c.lineCap = "round"
            c.strokeRect(1.75, 4.75, 12.5, 6.5)
            c.fillRect(4, 7, 1.5, 2.5)
            c.fillRect(7.25, 7, 1.5, 2.5)
            c.fillRect(10.5, 7, 1.5, 2.5)
            c.beginPath()
            c.moveTo(4, 12); c.lineTo(4, 14)
            c.moveTo(8, 12); c.lineTo(8, 14)
            c.moveTo(12, 12); c.lineTo(12, 14)
            c.stroke()
        }
    }
}
