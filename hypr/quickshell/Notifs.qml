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
    // ids of notifications seen in the centre; the bar bell counts the others
    property var seen: ({})
    readonly property int unread: server.trackedNotifications.values.filter(n => !seen[n.id]).length
    // what the bell showed last: it stays put while the centre that read them is open
    property int bellCount: 0
    onUnreadChanged: if (unread > 0) bellCount = unread
    onCentreOpenChanged: {
        if (centreOpen) markRead(server.trackedNotifications.values)
        else bellCount = 0
    }
    function markRead(list) {
        const s = Object.assign({}, seen)
        for (const n of list) s[n.id] = true
        seen = s
    }

    function hidePopup(n) {
        const h = Object.assign({}, hidden)
        h[n.id] = true
        hidden = h
    }
    function popupVisible(n) { return !hidden[n.id] }
    // a click or Enter on a notification: its default action, else its app's window.
    // With neither, a popup only goes away (it stays in the centre) and the centre does nothing.
    function open(n, popup) {
        const def = n.actions.find(a => a.identifier === "default")
        if (def) {
            const resident = n.resident
            centreOpen = false
            def.invoke()   // dismisses it too, unless it is resident
            if (resident) n.dismiss()
            return
        }
        if (finder.running) return
        finder.notif = n
        finder.popup = popup
        finder.running = true
    }
    // the most recently focused window of the app that sent n
    function windowOf(n, clients) {
        const norm = s => (s || "").toLowerCase().replace(/\.desktop$/, "")
        const names = [n.desktopEntry, n.appName]
        for (const name of names.slice()) {
            const entry = name ? DesktopEntries.heuristicLookup(name) : null
            if (entry) names.push(entry.id, entry.startupClass)
        }
        const wanted = names.map(norm).filter(s => s !== "")
        // a class may be reverse-DNS (org.mozilla.firefox) where the app says just "Firefox"
        const matches = c => [c.class, c.initialClass].map(norm).some(k => k !== "" && (wanted.includes(k) || wanted.includes(k.split(".").pop())))
        return clients.filter(c => c.mapped && matches(c)).sort((a, b) => a.focusHistoryID - b.focusHistoryID)[0]
    }
    Process {
        id: finder
        property var notif: null
        property bool popup: false
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const n = finder.notif
                if (!server.trackedNotifications.values.includes(n)) return   // closed meanwhile
                let clients = []
                try { clients = JSON.parse(text) } catch (e) {}
                const win = root.windowOf(n, clients)
                if (win) {
                    root.centreOpen = false
                    Quickshell.execDetached(["hyprctl", "dispatch", 'hl.dsp.focus({ window = "address:' + win.address + '" })'])
                    n.dismiss()
                } else if (finder.popup) root.hidePopup(n)
            }
        }
    }

    function clearAll() {
        for (const n of server.trackedNotifications.values.slice()) n.dismiss()
    }

    NotificationServer {
        id: server
        keepOnReload: true
        bodySupported: true
        actionsSupported: true
        imageSupported: false
        onNotification: n => {
            if (root.centreOpen) root.markRead([n])
            n.tracked = true
        }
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
