pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
import Quickshell.Services.UPower
import QtQuick

// Shared notification state: the server, which popups are already hidden, the centre.
Singleton {
    id: root
    property bool centreOpen: false
    // ids of notifications whose popup is gone (they stay in the centre)
    property var hidden: ({})
    readonly property var all: server.trackedNotifications
    readonly property int count: server.trackedNotifications.values.length

    function hidePopup(n) {
        const h = Object.assign({}, hidden)
        h[n.id] = true
        hidden = h
    }
    function popupVisible(n) { return !hidden[n.id] }
    function clearAll() {
        for (const n of server.trackedNotifications.values.slice()) n.dismiss()
    }

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: false
        onNotification: n => { n.tracked = true }
    }

    // low battery warnings at 10 and 5 minutes left (re-armed when charging)
    property int batWarned: 0
    readonly property var bat: UPower.displayDevice
    readonly property real batSecs: bat && bat.isPresent && bat.state === UPowerDeviceState.Discharging ? bat.timeToEmpty : 0
    onBatSecsChanged: {
        if (batSecs <= 0) {
            if (bat && bat.state !== UPowerDeviceState.Discharging) batWarned = 0
            return
        }
        const level = batSecs <= 300 ? 5 : batSecs <= 600 ? 10 : 0
        if (level && (batWarned === 0 || level < batWarned)) {
            batWarned = level
            warn.command = ["notify-send", "-u", "critical", "Battery low", "About " + level + " minutes left"]
            warn.running = true
        }
    }
    Process { id: warn }

    IpcHandler {
        target: "notifications"
        function toggle(): void { root.centreOpen = !root.centreOpen }
        function clear(): void { root.clearAll() }
    }
}
