import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Network panel under the bar (click the network item, or SUPER+SHIFT+N): wifi, Mullvad, Tailscale.
Scope {
    id: root

    IpcHandler {
        target: "network"
        function toggle(): void { Net.panelOpen = !Net.panelOpen }
    }

    // clicking anywhere else closes the panel
    HyprlandFocusGrab {
        windows: [win]
        active: Net.panelOpen
        onCleared: Net.panelOpen = false
    }

    PanelWindow {
        id: win
        visible: Net.panelOpen
        anchors { top: true; left: BarAnchor.has("net"); right: !BarAnchor.has("net") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("net", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 1080
        implicitHeight: 380
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        property string pending: ""     // ssid waiting for a password
        onVisibleChanged: if (visible) { pending = ""; pass.text = ""; Net.refresh(); keys.forceActiveFocus(); Qt.callLater(win.focusFirst) }

        // keyboard: arrows move between controls, Enter or Space presses one, delete is a right click
        function focusFirst() {
            const n = keys.nextItemInFocusChain(true)
            if (n && n !== keys) n.forceActiveFocus()
        }
        function nav(item, e) {
            if (e.key === Qt.Key_Down || e.key === Qt.Key_Right) { const n = item.nextItemInFocusChain(true); if (n) n.forceActiveFocus(); e.accepted = true }
            else if (e.key === Qt.Key_Up || e.key === Qt.Key_Left) { const n = item.nextItemInFocusChain(false); if (n) n.forceActiveFocus(); e.accepted = true }
        }
        function activate(e) { return e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space }
        // scroll the panel so the focused control is in view
        function reveal(item) {
            let f = item.parent
            while (f && f.contentY === undefined) f = f.parent
            if (!f) return
            const y = item.mapToItem(f.contentItem, 0, 0).y
            if (y < f.contentY) f.contentY = Math.max(0, y - 8)
            else if (y + item.height > f.contentY + f.height) f.contentY = y + item.height - f.height + 8
        }

        component Label: Text {
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            elide: Text.ElideRight
        }
        // section title with its icon and a switch on the right
        component Section: RowLayout {
            id: sec
            property string icon: "wifi"
            property string title: ""
            property string switchText: ""
            property bool switchOn: false
            signal toggled
            Layout.fillWidth: true
            spacing: 8
            StatIcon { kind: sec.icon; level: 1; color: Theme.accent }
            Label { text: sec.title; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
            Btn { text: sec.switchText; lit: sec.switchOn; onClicked: sec.toggled() }
        }
        component Btn: Rectangle {
            id: btn
            property alias text: t.text
            property bool lit: false
            signal clicked
            implicitWidth: t.implicitWidth + 16
            implicitHeight: 24
            color: lit ? Theme.accent : (m.containsMouse ? Theme.line : Theme.bgAlt)
            border.color: activeFocus ? Theme.bright : "transparent"
            border.width: 1
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(btn)
            Keys.onPressed: e => {
                if (win.activate(e)) { btn.clicked(); e.accepted = true }
                else win.nav(btn, e)
            }
            Label { id: t; anchors.centerIn: parent; color: btn.lit ? Theme.bg : Theme.text }
            MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; onClicked: btn.clicked() }
        }
        // selectable list row
        component Entry: Rectangle {
            id: row
            property alias text: l.text
            property string detail: ""
            property bool lit: false
            property string icon: ""
            property real level: 1
            signal clicked
            signal secondary
            Layout.fillWidth: true
            implicitHeight: 28
            color: m.containsMouse || activeFocus ? Theme.bgAlt : "transparent"
            border.color: activeFocus ? Theme.accent : "transparent"
            border.width: 1
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(row)
            Keys.onPressed: e => {
                if (win.activate(e)) { row.clicked(); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { row.secondary(); e.accepted = true }
                else win.nav(row, e)
            }
            RowLayout {
                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                spacing: 8
                StatIcon { visible: row.icon !== ""; kind: row.icon; level: row.level; color: row.lit ? Theme.bright : Theme.dim }
                Label { id: l; Layout.fillWidth: true; color: row.lit ? Theme.bright : Theme.text; font.bold: row.lit }
                Label { text: row.detail; color: Theme.dim }
            }
            MouseArea {
                id: m
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => mouse.button === Qt.RightButton ? row.secondary() : row.clicked()
            }
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            FocusScope {
                id: keys
                anchors.fill: parent
                Keys.onPressed: e => { if (e.key === Qt.Key_Down || e.key === Qt.Key_Up || e.key === Qt.Key_Left || e.key === Qt.Key_Right) { win.focusFirst(); e.accepted = true } }
                Keys.onEscapePressed: Net.panelOpen = false

                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        spacing: 16

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        contentHeight: colWifi.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: colWifi
                            width: parent.width
                            spacing: 2
                                Section {
                                            icon: "wifi"; title: "Wi-Fi"
                                    switchText: Net.wifiOn ? "on" : "off"; switchOn: Net.wifiOn
                                    onToggled: Net.setWifi(!Net.wifiOn)
                                }
                                Label {
                                    visible: Net.wifiOn && Net.networks.length === 0
                                    text: "no networks found"
                                    color: Theme.dim
                                }
                                Repeater {
                                    model: Net.wifiOn ? Net.networks : []
                                    delegate: Entry {
                                        required property var modelData
                                        text: modelData.ssid
                                        lit: modelData.active
                                        icon: "wifi"
                                        level: modelData.signal / 100
                                        detail: modelData.security !== "" ? "secured" : "open"
                                        onClicked: {
                                            if (modelData.active) Net.disconnectWifi()
                                            else if (modelData.security !== "" && !modelData.saved) { win.pending = modelData.ssid; pass.text = ""; pass.forceActiveFocus() }
                                            else Net.connectWifi(modelData.ssid)
                                        }
                                        onSecondary: if (modelData.saved) Net.forgetWifi(modelData.ssid)
                                    }
                                }
                                Label {
                                    visible: Net.wifiOn && Net.networks.length > 0
                                    text: "click: connect or disconnect, right click: forget"
                                    color: Theme.dim
                                    font.pixelSize: Theme.fontSize - 2
                                }
                                // password for a new secured network
                                Rectangle {
                                    visible: win.pending !== ""
                                    Layout.fillWidth: true
                                    implicitHeight: 30
                                    color: Theme.bgAlt
                                    TextInput {
                                        id: pass
                                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                        verticalAlignment: TextInput.AlignVCenter
                                        echoMode: TextInput.Password
                                        color: Theme.bright
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize
                                        clip: true
                                        Keys.onEscapePressed: { win.pending = ""; keys.forceActiveFocus() }
                                        Keys.onReturnPressed: { Net.connectWifi(win.pending, text); win.pending = ""; text = ""; keys.forceActiveFocus() }
                                        Label { visible: pass.text === ""; text: "password for " + win.pending; color: Theme.dim }
                                    }
                                }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        contentHeight: colMullvad.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: colMullvad
                            width: parent.width
                            spacing: 2
                                // ---- mullvad
                                Section {
                                    icon: "vpn"; title: "Mullvad"
                                    switchText: Net.mullvadUp ? "connected" : "connect"; switchOn: Net.mullvadUp
                                    onToggled: Net.setMullvad(!Net.mullvadUp)
                                }
                                Label { text: Net.mullvadInfo; color: Theme.dim; Layout.fillWidth: true }
                                // last picked countries, also in the list below
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 4
                                    visible: Net.mullvadRecent.length > 0
                                    Repeater {
                                        model: Net.mullvadRecent
                                        delegate: Btn {
                                            required property string modelData
                                            text: Net.countryName(modelData)
                                            lit: modelData === Net.mullvadCountry
                                            onClicked: Net.setMullvadCountry(modelData)
                                        }
                                    }
                                }
                                Rectangle {
                                    visible: Net.mullvadCountries.length > 0
                                    Layout.fillWidth: true
                                    implicitHeight: 26
                                    color: Theme.bgAlt
                                    TextInput {
                                        id: search
                                        anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                        verticalAlignment: TextInput.AlignVCenter
                                        color: Theme.bright
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize
                                        clip: true
                                        Keys.onEscapePressed: { text = ""; keys.forceActiveFocus() }
                                        Label { visible: search.text === "" && !search.activeFocus; text: "search countries"; color: Theme.dim }
                                    }
                                }
                                ListView {
                                    id: countryList
                                    visible: Net.mullvadCountries.length > 0
                                    Layout.fillWidth: true
                                    Layout.preferredHeight: 250
                                    clip: true
                                    boundsBehavior: Flickable.StopAtBounds
                                    model: Net.mullvadCountries.filter(c => c.name.toLowerCase().indexOf(search.text.trim().toLowerCase()) >= 0)
                                    delegate: Entry {
                                        required property var modelData
                                        width: countryList.width
                                        text: modelData.name
                                        lit: modelData.code === Net.mullvadCountry
                                        detail: modelData.code
                                        onClicked: Net.setMullvadCountry(modelData.code)
                                    }
                                }
                        }
                    }

                    Flickable {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        Layout.preferredWidth: 1
                        contentHeight: colTailscale.implicitHeight
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds

                        ColumnLayout {
                            id: colTailscale
                            width: parent.width
                            spacing: 2
                                // ---- tailscale
                                Section {
                                    icon: "vpn"; title: "Tailscale"
                                    switchText: Net.tailscaleUp ? "up" : "down"; switchOn: Net.tailscaleUp
                                    onToggled: Net.setTailscale(!Net.tailscaleUp)
                                }
                                Label {
                                    Layout.fillWidth: true
                                    color: Theme.dim
                                    text: Net.tailscaleState === "" ? "unavailable"
                                        : Net.tailscaleUp ? Net.tailscaleIp + "  ·  " + Net.tailscalePeers + " of " + Net.tailscalePeerList.length + " peers online"
                                        : Net.tailscaleState === "NeedsLogin" ? "needs login: run tailscale up" : Net.tailscaleState.toLowerCase()
                                }
                                Repeater {
                                    model: Net.tailscaleUp ? Net.tailscalePeerList : []
                                    delegate: Entry {
                                        required property var modelData
                                        text: modelData.name
                                        lit: modelData.online
                                        detail: (modelData.active ? "exit node  ·  " : modelData.exit ? "exit capable  ·  " : "") + modelData.ip
                                        onClicked: Net.copy(modelData.ip)
                                        onSecondary: if (modelData.exit) Net.setExitNode(modelData.active ? "" : modelData.ip)
                                    }
                                }
                                Label {
                                    visible: Net.tailscaleUp && Net.tailscalePeerList.length > 0
                                    text: "click: copy ip, right click: toggle exit node"
                                    color: Theme.dim
                                    font.pixelSize: Theme.fontSize - 2
                                }
                        }
                    }
                    }
                    Label {
                        visible: Net.error !== ""
                        Layout.fillWidth: true
                        text: Net.error
                        color: "#bf616a"
                        wrapMode: Text.Wrap
                        elide: Text.ElideNone
                    }
                }
            }
        }
    }
}
