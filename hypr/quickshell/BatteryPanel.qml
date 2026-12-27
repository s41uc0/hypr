import Quickshell
import Quickshell.Io
import Quickshell.Services.UPower
import QtQuick
import QtQuick.Layouts

// The battery under its bar item (a hover card, pinned by a click or `qs ipc call battery toggle`):
// percent, about how long is left, and the power modes.
Scope {
    IpcHandler {
        target: "battery"
        function toggle(): void { BatteryState.panelOpen = !BatteryState.panelOpen }
    }

    Panel {
        id: win
        anchorName: "battery"
        hoverable: true
        open: BatteryState.panelOpen
        onPinRequested: BatteryState.panelOpen = true
        onDismissed: BatteryState.panelOpen = false
        onOpened: modes.focusCurrent()
        padding: Theme.l
        implicitWidth: 330
        implicitHeight: col.implicitHeight + 2 * padding

        readonly property var bat: UPower.displayDevice
        readonly property bool present: bat !== null && bat.isPresent

        // UPower's own estimate, "about"; nothing while it has none
        readonly property string left: {
            if (!present) return "no battery"
            if (bat.state === UPowerDeviceState.FullyCharged) return "full"
            const charging = bat.state === UPowerDeviceState.Charging
            const secs = charging ? bat.timeToFull : bat.timeToEmpty
            if (!(secs > 0)) return charging ? "charging" : ""
            const min = Math.max(1, Math.round(secs / 60))
            const t = min < 60 ? min + " min" : Math.floor(min / 60) + " h " + String(min % 60).padStart(2, "0")
            return "about " + t + (charging ? " until full" : " left")
        }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: Theme.m
            RowLayout {
                Layout.fillWidth: true
                PanelLabel {
                    Layout.fillWidth: true
                    visible: win.present
                    text: win.present ? Math.round(win.bat.percentage * 100) + "%" : ""
                    color: Theme.bright
                    font.bold: true
                }
                PanelLabel { text: win.left }
            }
            PowerModes {
                id: modes
                Layout.fillWidth: true
            }
        }
    }
}
