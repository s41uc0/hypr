import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import "controls"

// Saver / Balanced / Performance, through power-profiles-daemon. Hidden without the daemon,
// Performance left out where the machine has none.
Segmented {
    id: root

    // Quickshell's PowerProfiles reads "Balanced" when there is no daemon, so ask the system bus
    property bool available: false

    model: {
        const list = [{ id: PowerProfile.PowerSaver, text: "Saver" }, { id: PowerProfile.Balanced, text: "Balanced" }]
        if (PowerProfiles.hasPerformanceProfile) list.push({ id: PowerProfile.Performance, text: "Performance" })
        return list
    }
    current: PowerProfiles.profile
    fill: true
    visible: available
    onPicked: id => { if (available) PowerProfiles.profile = id }

    Process {
        running: true
        command: ["busctl", "--system", "get-property", "org.freedesktop.UPower.PowerProfiles",
                  "/org/freedesktop/UPower/PowerProfiles", "org.freedesktop.UPower.PowerProfiles", "ActiveProfile"]
        onExited: code => root.available = code === 0
    }
}
