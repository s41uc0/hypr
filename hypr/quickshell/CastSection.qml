import Quickshell
import QtQuick
import QtQuick.Layouts

// What the cast panel shows: what to send (audio, a screen, a new virtual screen) and the devices to send it to.
ColumnLayout {
    id: section
    spacing: 8

    // with several screens the display panel and the cast panel are two tabs of one place (DisplayPanel uses this too)
    component Tabs: Row {
        id: bar
        property string current: ""
        visible: DisplayState.multi
        spacing: 6
        // the keyboard starts on the tab that is shown: after the panel has put it on its first control
        function focusLit() { if (visible) later.start() }
        Timer {
            id: later
            interval: 50
            onTriggered: { for (let i = 0; i < bar.children.length; i++) if (bar.children[i].lit) bar.children[i].forceActiveFocus() }
        }
        Repeater {
            model: [["displays", "Displays"], ["cast", "Cast"]]
            delegate: PanelButton {
                required property var modelData
                text: modelData[1]
                lit: bar.current === modelData[0]
                onClicked: if (!lit) CastState.show(modelData[0])
            }
        }
    }
    function focusFirst() { tabs.focusLit() }

    RowLayout {
        Layout.fillWidth: true
        Tabs { id: tabs; current: "cast" }
        PanelLabel { visible: !DisplayState.multi; text: "Cast"; color: Theme.accent; font.bold: true }
        Item { Layout.fillWidth: true }
        PanelButton { id: rescan; text: CastState.scanning ? "searching…" : "↻ rescan"; onClicked: CastState.scan() }
    }

    // what to send
    RowLayout {
        Layout.fillWidth: true
        spacing: 6
        Repeater {
            model: [["screen", "Screen"], ["monitor", "New screen"], ["audio", "Audio"]]
            delegate: PanelButton {
                required property var modelData
                Layout.fillWidth: true
                text: modelData[1]
                lit: CastState.mode === modelData[0]
                onClicked: {
                    CastState.mode = modelData[0]
                    CastState.source = modelData[0] === "screen" ? (Quickshell.screens[0] ? Quickshell.screens[0].name : "") : ""
                }
            }
        }
    }
    // which: the audio source (system output or a mixer output), or which screen when there is a choice
    Flow {
        Layout.fillWidth: true
        spacing: 6
        visible: CastState.mode === "audio" || (CastState.mode === "screen" && Quickshell.screens.length > 1)
        Repeater {
            model: CastState.mode === "audio"
                ? [{ label: "System output", value: "" }].concat(AudioState.cfg.outputs.map(o => ({ label: o.name, value: "hypr_out_" + o.id })))
                : Quickshell.screens.map(s => ({ label: s.name, value: s.name }))
            delegate: PanelButton {
                required property var modelData
                text: modelData.label
                fontSize: Theme.fontSize - 2
                lit: CastState.source === modelData.value
                onClicked: CastState.mode === "audio" ? CastState.castHere(modelData.value) : CastState.source = modelData.value
            }
        }
    }
    // audio: the spectrogram and what is playing on the TV (live, also while casting)
    Flow {
        visible: CastState.mode === "audio"
        Layout.fillWidth: true
        spacing: 6
        PanelButton {
            text: "spectrogram: " + (CastState.spectro ? "on" : "off")
            fontSize: Theme.fontSize - 2
            lit: CastState.spectro
            onClicked: CastState.spectro = !CastState.spectro
        }
        PanelButton {
            text: "now playing: " + (CastState.metadata ? "on" : "off")
            fontSize: Theme.fontSize - 2
            lit: CastState.metadata
            onClicked: CastState.metadata = !CastState.metadata
        }
    }

    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }

    PanelLabel {
        visible: CastState.groups.length === 0
        text: CastState.scanning ? "Looking for devices…" : "No devices"
        color: Theme.dim
    }
    Repeater {
        model: CastState.groups
        delegate: RowLayout {
            required property var modelData
            Layout.fillWidth: true
            spacing: 6
            PanelLabel { Layout.fillWidth: true; text: modelData.name }
            Repeater {
                model: modelData.devs
                delegate: PanelButton {
                    required property var modelData
                    readonly property bool active: CastState.castKey === modelData.kind + modelData.addr
                    readonly property string kindName: ({ chromecast: "Chromecast", airplay: "AirPlay", dlna: "DLNA" })[modelData.kind]
                    readonly property bool unpaired: modelData.kind === "airplay" && !modelData.paired
                    // AirPlay speakers (no video) cannot show a screen
                    enabled: CastState.mode === "audio" || modelData.video
                    text: active ? "■ " + kindName : (unpaired ? kindName + " (pair)" : kindName)
                    fontSize: Theme.fontSize - 2
                    lit: active
                    onClicked: active ? CastState.stop() : (unpaired ? CastState.pair(modelData) : CastState.start(modelData))
                }
            }
        }
    }
    // AirPlay pairing: the PIN the device shows
    RowLayout {
        visible: CastState.pairing !== null
        Layout.fillWidth: true
        spacing: 6
        PanelLabel {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: CastState.pinAsked ? "PIN shown on " + (CastState.pairing ? CastState.pairing.name : "") : "Pairing…"
            font.pixelSize: Theme.fontSize - 2
        }
        Rectangle {
            visible: CastState.pinAsked
            implicitWidth: 80; implicitHeight: 24
            color: Theme.bgAlt
            border.color: pinInput.activeFocus ? Theme.bright : "transparent"
            TextInput {
                id: pinInput
                anchors { fill: parent; margins: 5 }
                color: Theme.bright; font.family: Theme.font; font.pixelSize: Theme.fontSize
                inputMask: "9999"
                activeFocusOnTab: true
                onVisibleChanged: if (visible) forceActiveFocus()
                onAccepted: { CastState.sendPin(text); text = ""; rescan.forceActiveFocus() }
                // Escape gives up the pairing, not the whole panel
                Keys.onEscapePressed: { CastState.cancelPair(); rescan.forceActiveFocus() }
            }
        }
        PanelButton { text: "✕"; onClicked: { CastState.cancelPair(); rescan.forceActiveFocus() } }
    }
    PanelLabel {
        visible: CastState.preparing && CastState.status === ""
        text: "Starting…"
        color: Theme.dim
        font.pixelSize: Theme.fontSize - 2
    }
    PanelLabel {
        visible: CastState.status !== ""
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: CastState.status
        color: Theme.red
        font.pixelSize: Theme.fontSize - 2
    }
}
