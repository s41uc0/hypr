pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications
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

    IpcHandler {
        target: "notifications"
        function toggle(): void { root.centreOpen = !root.centreOpen }
        function clear(): void { root.clearAll() }
    }
}
