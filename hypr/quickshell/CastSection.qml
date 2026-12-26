import Quickshell
import QtQuick
import QtQuick.Layouts

// The cast part of the display panel: what to send (audio, a screen, a new virtual screen) and the devices to send it to.
ColumnLayout {
        spacing: 8

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: "Cast"
                color: Theme.accent; font.bold: true; font.family: Theme.font; font.pixelSize: Theme.fontSize
            }
            Text {
                text: CastState.scanning ? "searching…" : "↻ rescan"
                color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize
                MouseArea { anchors.fill: parent; onClicked: CastState.scan() }
            }
        }

        // what to send
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Repeater {
                model: [["screen", "Screen"], ["monitor", "New screen"], ["audio", "Audio"]]
                delegate: Rectangle {
                    required property var modelData
                    Layout.fillWidth: true
                    implicitHeight: 24
                    color: CastState.mode === modelData[0] ? Theme.accent : Theme.bgAlt
                    Text {
                        anchors.centerIn: parent
                        text: modelData[1]
                        color: CastState.mode === modelData[0] ? Theme.bg : Theme.text
                        font.family: Theme.font; font.pixelSize: Theme.fontSize
                    }
                    MouseArea {
                        anchors.fill: parent
                        onClicked: {
                            CastState.mode = modelData[0]
                            CastState.source = modelData[0] === "screen" ? (Quickshell.screens[0] ? Quickshell.screens[0].name : "") : ""
                        }
                    }
                }
            }
        }
        // which: the audio source (system output or a mixer output), or which screen
        Flow {
            Layout.fillWidth: true
            spacing: 6
            visible: CastState.mode !== "monitor"
            Repeater {
                model: CastState.mode === "audio"
                    ? [{ label: "System output", value: "" }].concat(AudioState.cfg.outputs.map(o => ({ label: o.name, value: "hypr_out_" + o.id })))
                    : Quickshell.screens.map(s => ({ label: s.name, value: s.name }))
                delegate: Rectangle {
                    required property var modelData
                    implicitWidth: lbl.implicitWidth + 20; implicitHeight: 24
                    color: CastState.source === modelData.value ? Theme.accent : Theme.bgAlt
                    Text { id: lbl; anchors.centerIn: parent; text: modelData.label; color: CastState.source === modelData.value ? Theme.bg : Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
                    MouseArea { anchors.fill: parent; onClicked: CastState.mode === "audio" ? CastState.castHere(modelData.value) : CastState.source = modelData.value }
                }
            }
        }
        // audio: the spectrogram and what is playing on the TV (live, also while casting)
        Flow {
            visible: CastState.mode === "audio"
            Layout.fillWidth: true
            spacing: 6
        Rectangle {
            implicitWidth: sp.implicitWidth + 20; implicitHeight: 24
            color: CastState.spectro ? Theme.accent : Theme.bgAlt
            Text { id: sp; anchors.centerIn: parent; text: "spectrogram: " + (CastState.spectro ? "on" : "off"); color: CastState.spectro ? Theme.bg : Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
            MouseArea { anchors.fill: parent; onClicked: CastState.spectro = !CastState.spectro }
        }
        Rectangle {
            implicitWidth: md.implicitWidth + 20; implicitHeight: 24
            color: CastState.metadata ? Theme.accent : Theme.bgAlt
            Text { id: md; anchors.centerIn: parent; text: "now playing: " + (CastState.metadata ? "on" : "off"); color: CastState.metadata ? Theme.bg : Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2 }
            MouseArea { anchors.fill: parent; onClicked: CastState.metadata = !CastState.metadata }
        }
        }
        Text {
            visible: CastState.mode === "monitor"
            Layout.fillWidth: true
            wrapMode: Text.Wrap
            text: "A virtual screen " + CastState.monitorSize + " to the right of the others; move windows onto it. Removed when the cast stops."
            color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
        }

        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: Theme.line }

        Text {
            visible: CastState.groups.length === 0
            text: CastState.scanning ? "Looking for devices…" : "No devices found on the network"
            color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize
        }
        Repeater {
            model: CastState.groups
            delegate: RowLayout {
                required property var modelData
                Layout.fillWidth: true
                spacing: 6
                Text {
                    Layout.fillWidth: true; elide: Text.ElideRight
                    text: modelData.name
                    color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize
                }
                Repeater {
                    model: modelData.devs
                    delegate: Rectangle {
                        required property var modelData
                        readonly property bool active: CastState.castKey === modelData.kind + modelData.addr
                        // AirPlay speakers (no video) cannot show a screen
                        readonly property bool ok: CastState.mode === "audio" || modelData.video
                        implicitWidth: proto.implicitWidth + 20; implicitHeight: 24
                        color: active ? Theme.accent : (hover.containsMouse && ok ? Theme.line : Theme.bgAlt)
                        opacity: ok ? 1 : 0.4
                        Text {
                            id: proto
                            anchors.centerIn: parent
                            text: active ? "■ " + kindName : (modelData.kind === "airplay" && !modelData.paired ? kindName + " (pair)" : kindName)
                            readonly property string kindName: ({ chromecast: "Chromecast", airplay: "AirPlay", dlna: "DLNA" })[modelData.kind]
                            color: active ? Theme.bg : Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
                        }
                        MouseArea {
                            id: hover
                            anchors.fill: parent; hoverEnabled: true
                            onClicked: if (ok) { active ? CastState.stop() : (modelData.kind === "airplay" && !modelData.paired ? CastState.pair(modelData) : CastState.start(modelData)) }
                        }
                    }
                }
            }
        }
        // AirPlay pairing: the PIN the device shows
        RowLayout {
            visible: CastState.pairing !== null
            Layout.fillWidth: true
            spacing: 6
            Text {
                Layout.fillWidth: true; wrapMode: Text.Wrap
                text: CastState.pinAsked ? "Type the PIN shown on " + (CastState.pairing ? CastState.pairing.name : "") + ":" : "Pairing… (the first time downloads its tools)"
                color: Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
            }
            Rectangle {
                visible: CastState.pinAsked
                implicitWidth: 80; implicitHeight: 24
                color: Theme.bgAlt
                TextInput {
                    id: pinInput
                    anchors { fill: parent; margins: 6 }
                    color: Theme.bright; font.family: Theme.font; font.pixelSize: Theme.fontSize
                    inputMask: "9999"
                    focus: CastState.pinAsked
                    onAccepted: { CastState.sendPin(text); text = "" }
                    Component.onCompleted: forceActiveFocus()
                }
            }
            Text {
                text: "✕"; color: Theme.dim; font.pixelSize: Theme.fontSize
                MouseArea { anchors.fill: parent; onClicked: CastState.cancelPair() }
            }
        }
        Text {
            visible: CastState.preparing && CastState.status === ""
            text: "Starting… (the first cast downloads its tools)"
            color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
        }
        Text {
            visible: CastState.status !== ""
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: CastState.status
            color: "#bf616a"; font.family: Theme.font; font.pixelSize: Theme.fontSize - 2
        }
}
