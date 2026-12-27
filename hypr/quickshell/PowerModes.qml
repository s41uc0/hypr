import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick

// Saver / Balanced / Performance, through power-profiles-daemon. Hidden without the daemon,
// Performance left out where the machine has none.
Row {
    id: root

    // Quickshell's PowerProfiles reads "Balanced" when there is no daemon, so ask the system bus
    property bool available: false
    readonly property var modes: {
        const list = [
            { profile: PowerProfile.PowerSaver, label: "Saver" },
            { profile: PowerProfile.Balanced, label: "Balanced" },
        ]
        if (PowerProfiles.hasPerformanceProfile)
            list.push({ profile: PowerProfile.Performance, label: "Performance" })
        return list
    }
    readonly property var current: PowerProfiles.profile

    function set(profile) {
        if (!available) return
        if (profile === PowerProfile.Performance && !PowerProfiles.hasPerformanceProfile) return
        PowerProfiles.profile = profile
    }
    // one mode up (+1) or down (-1), for the arrow keys
    function step(by) {
        const i = modes.findIndex(m => m.profile === current)
        set(modes[Math.max(0, Math.min(modes.length - 1, i + by))].profile)
    }

    visible: available
    spacing: 4
    activeFocusOnTab: true
    Keys.onLeftPressed: step(-1)
    Keys.onRightPressed: step(1)

    Process {
        running: true
        command: ["busctl", "--system", "get-property", "org.freedesktop.UPower.PowerProfiles",
                  "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles", "ActiveProfile"]
        onExited: code => root.available = code === 0
    }

    Repeater {
        model: root.modes
        Rectangle {
            id: mode
            required property var modelData
            readonly property bool on: root.current === modelData.profile
            width: label.implicitWidth + 20
            height: 34
            color: on ? Theme.accent : Theme.line
            border.width: root.activeFocus && on ? 2 : 0
            border.color: Theme.bright
            Text {
                id: label
                anchors.centerIn: parent
                text: mode.modelData.label
                color: mode.on ? Theme.bg : Theme.text
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
            }
            MouseArea {
                anchors.fill: parent
                onClicked: root.set(mode.modelData.profile)
            }
        }
    }
}
