pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Network state for the bar and NetworkPanel.qml: NetworkManager (wifi), Mullvad and Tailscale, all via their CLIs.
Scope {
    id: root
    property bool panelOpen: false
    property string error: ""

    // wifi
    property bool wifiOn: true
    property string wifiSsid: ""          // connected network, "" when none
    property real wifiSignal: 0           // 0..1 of the connected network
    property var networks: []             // { ssid, signal, security, active, saved }
    property var saved: []

    // mullvad
    property bool mullvadUp: false
    property string mullvadInfo: ""
    property var mullvadCountries: []     // { name, code }
    property string mullvadCountry: ""
    property var mullvadRecent: []        // last 3 country codes picked, newest first

    // tailscale
    property string tailscaleState: ""    // Running, Stopped, NeedsLogin ...
    property string tailscaleIp: ""
    property var tailscalePeerList: []    // { name, ip, os, online, exit, active }
    property int tailscalePeers: 0

    readonly property bool tailscaleUp: tailscaleState === "Running"

    function refresh() {
        savedProc.running = true
        radioProc.running = true
        wifiProc.running = true
        mullvadProc.running = true
        tailscaleProc.running = true
    }

    function run(cmd, after) {
        error = ""
        act.cmd = cmd
        act.after = after || null
        act.running = true
    }

    // IN-USE:SIGNAL:SECURITY:SSID, the ssid last and with ":" escaped as "\:"
    function splitNm(line) {
        const p = line.split(":")
        if (p.length < 4) return null
        return { active: p[0] === "*", signal: parseInt(p[1]) || 0, security: p[2],
                 ssid: p.slice(3).join(":").replace(/\\:/g, ":").replace(/\\\\/g, "\\") }
    }

    function connectWifi(ssid, password) {
        const cmd = ["nmcli", "dev", "wifi", "connect", ssid]
        if (password) cmd.push("password", password)
        run(cmd)
    }
    function forgetWifi(ssid) { run(["nmcli", "connection", "delete", "id", ssid]) }
    function disconnectWifi() { run(["nmcli", "connection", "down", "id", wifiSsid]) }
    function setWifi(on) { run(["nmcli", "radio", "wifi", on ? "on" : "off"]) }

    function setMullvad(on) { run(["mullvad", on ? "connect" : "disconnect"]) }
    function setMullvadCountry(code) {
        mullvadRecent = [code].concat(mullvadRecent.filter(c => c !== code)).slice(0, 3)
        saveRecent.command = ["sh", "-c", 'mkdir -p "$HOME/.local/state" && printf "%s\\n" "$@" > "$HOME/.local/state/hypr-mullvad-recent"', "sh"].concat(mullvadRecent)
        saveRecent.running = true
        run(["mullvad", "relay", "set", "location", code], () => run(["mullvad", "reconnect"]))
    }

    function countryName(code) { const c = mullvadCountries.find(c => c.code === code); return c ? c.name : code }
    function copy(text) { run(["wl-copy", text]) }

    function setTailscale(on) { run(on ? ["tailscale", "up"] : ["tailscale", "down"]) }
    function setExitNode(ip) { run(["tailscale", "set", "--exit-node=" + ip]) }

    Process {
        id: act
        property var cmd: []
        property var after: null
        command: cmd
        stderr: StdioCollector { id: actErr }
        onExited: code => {
            if (code !== 0) root.error = actErr.text.trim().split("\n").pop()
            else if (after) after()
            refreshTimer.restart()
        }
    }
    Timer { id: refreshTimer; interval: 1500; onTriggered: root.refresh() }
    Timer { interval: 5000; running: root.panelOpen; repeat: true; onTriggered: root.refresh() }
    Timer { interval: 30000; running: !root.panelOpen; repeat: true; triggeredOnStart: true; onTriggered: root.refresh() }

    Process { id: saveRecent }
    Process {
        running: true
        command: ["sh", "-c", 'cat "$HOME/.local/state/hypr-mullvad-recent" 2>/dev/null']
        stdout: StdioCollector { onStreamFinished: root.mullvadRecent = text.split("\n").filter(c => c !== "").slice(0, 3) }
    }
    Process {
        id: radioProc
        command: ["nmcli", "radio", "wifi"]
        stdout: StdioCollector { onStreamFinished: root.wifiOn = text.trim() === "enabled" }
    }
    Process {
        id: savedProc
        command: ["nmcli", "-t", "-f", "NAME", "connection", "show"]
        stdout: StdioCollector { onStreamFinished: root.saved = text.trim().split("\n") }
    }
    Process {
        id: wifiProc
        command: ["nmcli", "-t", "-f", "IN-USE,SIGNAL,SECURITY,SSID", "dev", "wifi", "list", "--rescan", "no"]
        stdout: StdioCollector {
            onStreamFinished: {
                const best = {}
                for (const line of text.split("\n")) {
                    const n = root.splitNm(line)
                    if (!n || n.ssid === "") continue
                    const old = best[n.ssid]
                    if (old && !n.active && (old.active || old.signal >= n.signal)) continue
                    n.saved = root.saved.indexOf(n.ssid) >= 0
                    best[n.ssid] = n
                }
                const list = Object.values(best)
                list.sort((a, b) => (b.active - a.active) || (b.signal - a.signal))
                root.networks = list
                const a = list.find(n => n.active)
                root.wifiSsid = a ? a.ssid : ""
                root.wifiSignal = a ? a.signal / 100 : 0
            }
        }
    }

    Process {
        id: mullvadProc
        command: ["mullvad", "status"]
        stdout: StdioCollector {
            onStreamFinished: {
                const lines = text.trim().split("\n").map(l => l.trim())
                root.mullvadUp = lines[0].startsWith("Connected")
                const relay = lines.find(l => l.startsWith("Relay:"))
                root.mullvadInfo = root.mullvadUp && relay ? relay.replace("Relay:", "").trim() : lines[0].toLowerCase()
                if (root.mullvadCountries.length === 0) countriesProc.running = true
                locProc.running = true
            }
        }
        onExited: code => { if (code !== 0) { root.mullvadUp = false; root.mullvadInfo = "unavailable" } }
    }
    Process {
        id: countriesProc
        command: ["mullvad", "relay", "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const l of text.split("\n")) {
                    const m = l.match(/^(\S.*?) \((\w+)\)\s*$/)
                    if (m) out.push({ name: m[1], code: m[2] })
                }
                root.mullvadCountries = out
            }
        }
    }
    Process {
        id: locProc
        command: ["mullvad", "relay", "get"]
        stdout: StdioCollector {
            onStreamFinished: {
                const m = text.match(/Location:\s+country\s+(\w+)/i)
                root.mullvadCountry = m ? m[1] : ""
            }
        }
    }

    Process {
        id: tailscaleProc
        command: ["tailscale", "status", "--json"]
        stdout: StdioCollector {
            onStreamFinished: {
                let j
                try { j = JSON.parse(text) } catch (e) { root.tailscaleState = ""; return }
                root.tailscaleState = j.BackendState || ""
                root.tailscaleIp = j.Self && j.Self.TailscaleIPs ? j.Self.TailscaleIPs[0] : ""
                const peers = Object.values(j.Peer || {})
                root.tailscalePeers = peers.filter(p => p.Online).length
                const list = peers.map(p => ({
                    name: p.HostName || (p.DNSName || "").split(".")[0],
                    ip: p.TailscaleIPs ? p.TailscaleIPs[0] : "",
                    os: p.OS || "",
                    online: p.Online === true,
                    exit: p.ExitNodeOption === true,
                    active: p.ExitNode === true
                }))
                list.sort((a, b) => (b.online - a.online) || a.name.localeCompare(b.name))
                root.tailscalePeerList = list
            }
        }
    }
}
