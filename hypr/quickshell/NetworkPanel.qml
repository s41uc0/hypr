import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Network panel under the bar (click the network item, or SUPER+SHIFT+N): wifi, Mullvad, Tailscale.
// One column; long lists are cut off behind "more", the countries are behind one click.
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
        onDismissed: Net.panelOpen = false
        implicitWidth: 380
        implicitHeight: Math.min((win.screen ? win.screen.height : 800) - Theme.barHeight - 14,
                                 col.implicitHeight + (err.visible ? err.implicitHeight + 8 : 0) + 2 * padding)

        property string pending: ""          // ssid waiting for a password
        property bool allNetworks: false
        property bool allPeers: false
        property bool countries: false       // the country search and list
        readonly property int fewNetworks: 4
        readonly property int fewPeers: 4
        readonly property var nets: Net.wifiOn ? Net.networks : []
        readonly property var peers: Net.tailscaleUp ? Net.tailscalePeerList : []
        readonly property var matches: Net.mullvadCountries.filter(c => c.name.toLowerCase().indexOf(search.text.trim().toLowerCase()) >= 0)

        onOpened: {
            pending = ""; pass.text = ""; search.text = ""
            allNetworks = false; allPeers = false; countries = false
            flick.contentY = 0
            Net.refresh()
        }

        // section title with its icon, state and a switch
        component Section: RowLayout {
            id: sec
            property string icon: "wifi"
            property string title: ""
            property string info: ""
            property bool on: false
            signal toggled()
            Layout.fillWidth: true
            spacing: 8
            StatIcon { kind: sec.icon; level: 1; color: Theme.accent }
            PanelLabel { text: sec.title; color: Theme.accent; font.bold: true }
            PanelLabel { Layout.fillWidth: true; horizontalAlignment: Text.AlignRight; text: sec.info; color: Theme.dim; font.pixelSize: Theme.fontSize - 2 }
            PanelButton { implicitWidth: 40; text: sec.on ? "on" : "off"; lit: sec.on; onClicked: sec.toggled() }
        }
        component Line: Rectangle { Layout.fillWidth: true; Layout.topMargin: 4; Layout.bottomMargin: 4; implicitHeight: 1; color: Theme.line }

        Flickable {
            id: flick
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: err.visible ? err.top : parent.bottom; bottomMargin: err.visible ? 8 : 0 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: flick.width
                spacing: 2

                // ---- wifi
                Section {
                    icon: "wifi"; title: "Wi-Fi"
                    on: Net.wifiOn
                    onToggled: Net.setWifi(!Net.wifiOn)
                }
                PanelLabel {
                    visible: Net.wifiOn && Net.networks.length === 0
                    text: "no networks found"
                    color: Theme.dim
                }
                // by index, so a refresh keeps the rows (and the keyboard focus)
                Repeater {
                    model: win.allNetworks ? win.nets.length : Math.min(win.fewNetworks, win.nets.length)
                    delegate: PanelRow {
                        required property int index
                        readonly property var net: win.nets[index] || ({ ssid: "", signal: 0, security: "", active: false, saved: false })
                        text: net.ssid
                        lit: net.active
                        icon: "wifi"
                        level: net.signal / 100
                        detail: net.security === "" ? "open" : ""
                        action: net.saved ? "forget" : ""
                        confirm: true
                        onClicked: {
                            if (net.active) Net.disconnectWifi()
                            else if (net.security !== "" && !net.saved) { win.pending = net.ssid; pass.text = ""; pass.forceActiveFocus() }
                            else Net.connectWifi(net.ssid)
                        }
                        onSecondary: Net.forgetWifi(net.ssid)
                    }
                }
                PanelRow {
                    visible: win.nets.length > win.fewNetworks
                    text: win.allNetworks ? "fewer" : (win.nets.length - win.fewNetworks) + " more"
                    onClicked: win.allNetworks = !win.allNetworks
                }
                // password for a new secured network
                Rectangle {
                    visible: win.pending !== ""
                    Layout.fillWidth: true
                    implicitHeight: 30
                    color: Theme.bgAlt
                    border.color: pass.activeFocus ? Theme.accent : "transparent"
                    border.width: 1
                    TextInput {
                        id: pass
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        echoMode: TextInput.Password
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        clip: true
                        Keys.onEscapePressed: { win.pending = ""; win.takeFocus() }
                        Keys.onReturnPressed: { Net.connectWifi(win.pending, text); win.pending = ""; text = ""; win.takeFocus() }
                        PanelLabel { visible: pass.text === ""; anchors.verticalCenter: parent.verticalCenter; width: parent.width; text: "password for " + win.pending; color: Theme.dim }
                    }
                }

                Line {}

                // ---- mullvad
                Section {
                    icon: "vpn"; title: "Mullvad"
                    info: Net.mullvadInfo
                    on: Net.mullvadUp
                    onToggled: Net.setMullvad(!Net.mullvadUp)
                }
                // last picked countries, then the rest
                Flow {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 4
                    visible: Net.mullvadCountries.length > 0 || Net.mullvadRecent.length > 0
                    Repeater {
                        model: Net.mullvadRecent
                        delegate: PanelButton {
                            required property string modelData
                            text: Net.countryName(modelData)
                            lit: modelData === Net.mullvadCountry
                            onClicked: Net.setMullvadCountry(modelData)
                        }
                    }
                    PanelButton {
                        visible: Net.mullvadCountries.length > 0
                        text: win.countries ? "countries ▴" : "countries ▾"
                        tone: Theme.dim
                        onClicked: {
                            win.countries = !win.countries
                            search.text = ""
                            if (win.countries) Qt.callLater(search.forceActiveFocus)
                        }
                    }
                }
                Rectangle {
                    visible: win.countries
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    implicitHeight: 26
                    color: Theme.bgAlt
                    border.color: search.activeFocus ? Theme.accent : "transparent"
                    border.width: 1
                    TextInput {
                        id: search
                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                        verticalAlignment: TextInput.AlignVCenter
                        activeFocusOnTab: true
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize
                        clip: true
                        Keys.onEscapePressed: { text = ""; win.countries = false; win.takeFocus() }
                        PanelLabel { visible: search.text === ""; anchors.verticalCenter: parent.verticalCenter; text: "search countries"; color: Theme.dim }
                    }
                }
                Flickable {
                    id: countryList
                    visible: win.countries
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.min(6 * 28, countryCol.implicitHeight)
                    contentHeight: countryCol.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds
                    ColumnLayout {
                        id: countryCol
                        width: countryList.width
                        spacing: 0
                        Repeater {
                            model: win.countries ? win.matches : []
                            delegate: PanelRow {
                                required property var modelData
                                text: modelData.name
                                lit: modelData.code === Net.mullvadCountry
                                detail: modelData.code
                                onClicked: {
                                    const code = modelData.code
                                    win.countries = false
                                    win.takeFocus()
                                    Net.setMullvadCountry(code)
                                }
                            }
                        }
                    }
                }

                Line {}

                // ---- tailscale
                Section {
                    icon: "vpn"; title: "Tailscale"
                    info: Net.tailscaleState === "" ? "unavailable"
                        : Net.tailscaleUp ? Net.tailscaleIp
                        : Net.tailscaleState === "NeedsLogin" ? "needs login: run tailscale up" : Net.tailscaleState.toLowerCase()
                    on: Net.tailscaleUp
                    onToggled: Net.setTailscale(!Net.tailscaleUp)
                }
                // click copies the address
                Repeater {
                    model: win.allPeers ? win.peers.length : Math.min(win.fewPeers, win.peers.length)
                    delegate: PanelRow {
                        required property int index
                        readonly property var peer: win.peers[index] || ({ name: "", ip: "", online: false, exit: false, active: false })
                        text: peer.name
                        lit: peer.active
                        opacity: peer.online ? 1 : 0.5
                        detail: (peer.active ? "exit node  ·  " : "") + peer.ip
                        action: peer.active ? "stop exit" : peer.exit ? "use as exit" : ""
                        onClicked: Net.copy(peer.ip)
                        onSecondary: Net.setExitNode(peer.active ? "" : peer.ip)
                    }
                }
                PanelRow {
                    visible: win.peers.length > win.fewPeers
                    text: win.allPeers ? "fewer" : (win.peers.length - win.fewPeers) + " more"
                    onClicked: win.allPeers = !win.allPeers
                }
            }
        }
        PanelLabel {
            id: err
            visible: Net.error !== ""
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
            text: Net.error
            color: Theme.red
            wrapMode: Text.Wrap
            elide: Text.ElideNone
        }
    }
}
