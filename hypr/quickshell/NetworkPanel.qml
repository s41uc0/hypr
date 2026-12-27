import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "controls"

// Network panel under the bar (the network item, or SUPER+SHIFT+N): Wi-Fi, Tailscale and Mullvad, each
// with a switch. Hovering the item gives a card with those three; pinned, one of them folds open at a
// time (remembered): networks, devices and exit node, country.
Scope {
    id: root

    IpcHandler {
        target: "network"
        function toggle(): void { Net.panelOpen = !Net.panelOpen }
    }

    Panel {
        id: win
        anchorName: "net"
        open: Net.panelOpen
        hoverable: true
        onPinRequested: Net.panelOpen = true
        onDismissed: Net.panelOpen = false
        padding: 1
        implicitWidth: 350
        implicitHeight: Math.min((win.screen ? win.screen.height : 800) - Theme.barHeight - 14,
                                 col.implicitHeight + (err.visible ? err.implicitHeight + Theme.m : 0) + 2 * (Theme.m + padding))

        property string pending: ""          // ssid waiting for a password
        property bool allNetworks: false
        property bool allPeers: false
        property string copied: ""           // the address just copied
        readonly property int fewNetworks: 4
        readonly property int fewPeers: 4
        readonly property int inset: 37      // of what is inside a section
        readonly property var nets: Net.wifiOn ? Net.networks : []
        readonly property var peers: Net.tailscaleUp ? Net.tailscalePeerList : []
        readonly property var exitPeers: peers.filter(p => p.exit || p.active)
        readonly property var exitPeer: peers.find(p => p.active) || null
        // the last picked countries on top
        readonly property var countries: Net.mullvadRecent.map(c => ({ id: c, text: Net.countryName(c), detail: c, group: "Recent" }))
            .concat(Net.mullvadCountries.filter(c => Net.mullvadRecent.indexOf(c.code) < 0)
                                        .map(c => ({ id: c.code, text: c.name, detail: c.code, group: "Countries" })))

        onShownChanged: if (shown) Net.refresh()
        onOpened: {
            pending = ""; pass.clear()
            allNetworks = false; allPeers = false
            flick.contentY = 0
            const head = { wifi: wifiHead, tailscale: tailHead, mullvad: mullHead }[Net.section]
            if (head) head.focusHead()
        }

        Binding { target: Net; property: "watching"; value: win.shown }
        Timer { id: uncopy; interval: 1500; onTriggered: win.copied = "" }

        // a section's title with its state and switch; the title folds it open
        component Head: RowLayout {
            id: head
            property string key: ""
            property string title: ""
            property string info: ""
            property color tone: Theme.dim
            property alias checked: sw.checked
            readonly property bool unfolded: win.pinned && Net.section === key
            signal toggled()
            function focusHead() { expander.forceActiveFocus() }
            Layout.fillWidth: true
            spacing: 0

            Rectangle {
                id: expander
                Layout.fillWidth: true
                implicitHeight: Theme.xxl
                color: over.containsMouse || Nav.ringed(expander) ? Theme.bgAlt : "transparent"
                activeFocusOnTab: true
                function toggle() {
                    if (win.pinned) Net.fold(head.key)
                    else { Net.unfold(head.key); win.pin() }
                }
                Keys.onPressed: e => { if (Nav.activate(e)) { if (!e.isAutoRepeat) toggle(); e.accepted = true } }
                MouseArea {
                    id: over
                    anchors.fill: parent
                    hoverEnabled: true
                    onPressed: expander.forceActiveFocus()
                    onClicked: expander.toggle()
                }
                Icon {
                    id: chevron
                    anchors { left: parent.left; leftMargin: Theme.l; verticalCenter: parent.verticalCenter }
                    path: Icons.chevronDown
                    size: 11
                    stroke: 3
                    color: Theme.dim
                    rotation: head.unfolded ? 180 : 0
                    Behavior on rotation { NumberAnimation { duration: Theme.openMs; easing.type: Easing.OutCubic } }
                }
                Text {
                    id: name
                    anchors { left: chevron.right; leftMargin: Theme.m; verticalCenter: parent.verticalCenter }
                    text: head.title
                    color: Theme.bright
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    font.bold: true
                }
                Text {
                    anchors { left: name.right; leftMargin: Theme.m; right: parent.right; rightMargin: Theme.s; verticalCenter: parent.verticalCenter }
                    text: head.info
                    elide: Text.ElideRight
                    color: head.tone
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                }
                FocusRing {}
            }
            Switch {
                id: sw
                Layout.rightMargin: Theme.l - 2
                onToggled: head.toggled()
            }
        }

        // what a section folds open to
        component Fold: Item {
            id: fold
            property bool unfolded: false
            default property alias content: inner.data
            Layout.fillWidth: true
            implicitHeight: unfolded && inner.implicitHeight > 0 ? inner.implicitHeight + Theme.s : 0
            visible: unfolded || height > 0
            enabled: unfolded
            clip: true
            Behavior on implicitHeight { NumberAnimation { duration: Theme.moveMs; easing.type: Easing.OutCubic } }
            ColumnLayout {
                id: inner
                width: fold.width
                spacing: 0
            }
        }

        // a label and a dropdown inside a section
        component Choice: RowLayout {
            id: choice
            property string title: ""
            Layout.fillWidth: true
            Layout.leftMargin: win.inset
            Layout.rightMargin: Theme.l
            Layout.topMargin: Theme.xs
            spacing: Theme.m
            PanelLabel { text: choice.title; Layout.fillWidth: true }
        }

        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: Theme.m; bottom: err.visible ? err.top : parent.bottom; bottomMargin: Theme.m }
            contentHeight: col.implicitHeight
            interactive: contentHeight > height   // else a click on empty space would not reach a card
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: flick.width
                spacing: 0

                // ---- wifi
                Head {
                    id: wifiHead
                    key: "wifi"; title: "Wi-Fi"
                    checked: Net.wifiOn
                    info: Net.wifiTarget !== "" ? "connecting to " + Net.wifiTarget
                        : Net.wifiBusy ? "switching…"
                        : !Net.wifiOn ? "off" : Net.wifiSsid !== "" ? Net.wifiSsid : "not connected"
                    tone: Net.wifiBusy ? Theme.change : Net.wifiOn && Net.wifiSsid !== "" ? Theme.live : Theme.dim
                    onToggled: Net.setWifi(!Net.wifiOn)
                }
                Fold {
                    unfolded: wifiHead.unfolded
                    PanelLabel {
                        visible: Net.wifiOn && Net.networks.length === 0
                        Layout.leftMargin: win.inset
                        text: "no networks found"
                        color: Theme.dim
                    }
                    // by index, so a refresh keeps the rows (and the keyboard focus)
                    Repeater {
                        model: win.allNetworks ? win.nets.length : Math.min(win.fewNetworks, win.nets.length)
                        delegate: ListRow {
                            required property int index
                            readonly property var net: win.nets[index] || ({ ssid: "", signal: 0, security: "", active: false, saved: false })
                            readonly property bool busy: net.ssid === Net.wifiTarget
                            Layout.fillWidth: true
                            indent: win.inset
                            text: net.ssid
                            lit: net.active && !busy
                            icon: net.signal > 55 ? Icons.wifi : Icons.wifiWeak
                            iconColor: busy ? Theme.change : net.active ? Theme.live : Theme.dim
                            detail: busy ? "connecting…" : net.active ? "connected" : net.security === "" ? "open" : ""
                            detailColor: busy ? Theme.change : net.active ? Theme.live : Theme.dim
                            action: net.saved ? "forget" : ""
                            confirm: true
                            onClicked: {
                                if (net.active) Net.disconnectWifi()
                                else if (net.security !== "" && !net.saved) { win.pending = net.ssid; pass.clear(); Qt.callLater(pass.focusInput) }
                                else Net.connectWifi(net.ssid)
                            }
                            onSecondary: Net.forgetWifi(net.ssid)
                        }
                    }
                    ListRow {
                        visible: win.nets.length > win.fewNetworks
                        Layout.fillWidth: true
                        indent: win.inset
                        textColor: Theme.dim
                        text: win.allNetworks ? "fewer" : (win.nets.length - win.fewNetworks) + " more"
                        onClicked: win.allNetworks = !win.allNetworks
                    }
                    // password for a new secured network
                    TextField {
                        id: pass
                        visible: win.pending !== ""
                        Layout.fillWidth: true
                        Layout.leftMargin: win.inset
                        Layout.rightMargin: Theme.l
                        Layout.topMargin: Theme.xs
                        password: true
                        holdsEscape: true
                        placeholder: "password for " + win.pending
                        onAccepted: text => { Net.connectWifi(win.pending, text); win.pending = ""; clear(); wifiHead.focusHead() }
                        onCancelled: { win.pending = ""; clear(); wifiHead.focusHead() }
                    }
                }

                // ---- tailscale
                Head {
                    id: tailHead
                    key: "tailscale"; title: "Tailscale"
                    checked: Net.tailscaleBusy && Net.tailscaleWant !== "exit" ? Net.tailscaleWant === "up" : Net.tailscaleUp
                    info: Net.tailscaleBusy ? (Net.tailscaleWant === "down" ? "disconnecting…" : Net.tailscaleWant === "exit" ? "switching…" : "connecting…")
                        : Net.tailscaleState === "" ? "unavailable"
                        : Net.tailscaleState === "NeedsLogin" ? "needs login: run tailscale up"
                        : !Net.tailscaleUp ? (Net.tailscaleState === "Stopped" ? "off" : Net.tailscaleState.toLowerCase())
                        : win.exitPeer ? "via " + win.exitPeer.name : Net.tailscaleIp
                    tone: Net.tailscaleBusy ? Theme.change : Net.tailscaleUp ? Theme.live : Theme.dim
                    onToggled: Net.setTailscale(!checked)
                }
                Fold {
                    unfolded: tailHead.unfolded
                    // click copies the address
                    Repeater {
                        model: win.allPeers ? win.peers.length : Math.min(win.fewPeers, win.peers.length)
                        delegate: ListRow {
                            required property int index
                            readonly property var peer: win.peers[index] || ({ name: "", ip: "", os: "", online: false, exit: false, active: false })
                            Layout.fillWidth: true
                            indent: win.inset
                            text: peer.name
                            icon: /android|ios/i.test(peer.os) ? Icons.phone : Icons.server
                            iconColor: peer.active ? Theme.live : Theme.dim
                            lit: peer.active
                            opacity: peer.online ? 1 : 0.55
                            detail: win.copied === peer.ip ? "copied" : (peer.active ? "exit · " : "") + peer.ip
                            action: peer.active ? "stop exit" : peer.exit ? "use as exit" : ""
                            onClicked: { Net.copy(peer.ip); win.copied = peer.ip; uncopy.restart() }
                            onSecondary: Net.setExitNode(peer.active ? "" : peer.ip)
                        }
                    }
                    ListRow {
                        visible: win.peers.length > win.fewPeers
                        Layout.fillWidth: true
                        indent: win.inset
                        textColor: Theme.dim
                        text: win.allPeers ? "fewer" : (win.peers.length - win.fewPeers) + " more"
                        onClicked: win.allPeers = !win.allPeers
                    }
                    // this machine's own address
                    ListRow {
                        visible: Net.tailscaleUp
                        Layout.fillWidth: true
                        indent: win.inset
                        text: "this device"
                        icon: Icons.display
                        detail: win.copied === Net.tailscaleIp ? "copied" : Net.tailscaleIp
                        onClicked: { Net.copy(Net.tailscaleIp); win.copied = Net.tailscaleIp; uncopy.restart() }
                    }
                    Choice {
                        visible: Net.tailscaleUp
                        title: "Exit node"
                        Dropdown {
                            Layout.preferredWidth: 180
                            items: [{ id: "", text: "None" }].concat(win.exitPeers.map(p => ({ id: p.ip, text: p.name })))
                            current: win.exitPeer ? win.exitPeer.ip : ""
                            onPicked: id => Net.setExitNode(id)
                        }
                    }
                }

                // ---- mullvad
                Head {
                    id: mullHead
                    key: "mullvad"; title: "Mullvad"
                    checked: Net.mullvadBusy ? Net.mullvadWant !== "disconnect" : Net.mullvadUp
                    info: Net.mullvadBusy ? (Net.mullvadWant === "disconnect" || Net.mullvadState === "Disconnecting" ? "disconnecting…" : "connecting…")
                        : Net.mullvadUp ? Net.mullvadInfo
                        : Net.mullvadState === "Disconnected" ? "off" : Net.mullvadInfo
                    tone: Net.mullvadBusy ? Theme.change : Net.mullvadUp ? Theme.live : Theme.dim
                    onToggled: Net.setMullvad(!checked)
                }
                Fold {
                    unfolded: mullHead.unfolded
                    Choice {
                        title: "Country"
                        Dropdown {
                            Layout.preferredWidth: 180
                            enabled: win.countries.length > 0
                            items: win.countries
                            current: Net.mullvadCountry
                            label: chosen ? "" : "choose"
                            onPicked: id => Net.setMullvadCountry(id)
                        }
                    }
                }
            }
        }
        PanelLabel {
            id: err
            visible: Net.error !== ""
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: Theme.l; rightMargin: Theme.l; bottomMargin: Theme.m }
            text: Net.error
            color: Theme.red
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
    }
}
