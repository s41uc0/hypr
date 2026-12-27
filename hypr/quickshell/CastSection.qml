import Quickshell
import QtQuick
import QtQuick.Layouts
import "controls"

// What the cast panel shows: what is casting (with Stop), what to send (a screen, a new virtual screen,
// a window, audio) and the devices to send it to. `card`: only what is casting (the hover card).
ColumnLayout {
    id: section
    spacing: Theme.m
    property bool card: false

    function focusFirst() {
        if (CastState.typeDevice) typeName()
        else if (!CastState.casting) what.focusCurrent()
    }
    function typeName() { filter.clear(); filter.focusInput() }
    Connections { target: CastState; function onDeviceTyping() { if (!section.card) section.typeName() } }

    // AirPlay speakers (no video) cannot show a screen
    function audioOnly(d) { return CastState.mode !== "audio" && !d.video }
    function matches(d) { return d.name.toLowerCase().includes(filter.text.trim().toLowerCase()) }
    // what Enter in the device field casts to: the first match, a Chromecast before the other protocols of a device
    readonly property var target: {
        if (filter.text.trim() === "") return null
        const found = CastState.devices.filter(d => matches(d) && !audioOnly(d))
        return found.find(d => d.kind === "chromecast") || found[0] || null
    }
    function castTarget() {
        const d = target
        if (!d) return
        if (d.kind === "airplay" && !d.paired) { CastState.pair(d); return }
        CastState.start(d)
        CastState.panelOpen = false
    }

    readonly property var kindNames: ({ chromecast: "Chromecast", airplay: "AirPlay", dlna: "DLNA" })
    readonly property color stateColor: CastState.connecting ? Theme.change : Theme.live

    // what is casting, and where
    Rectangle {
        visible: CastState.casting
        Layout.fillWidth: true
        implicitHeight: now.implicitHeight + 2 * Theme.m + 3
        color: Theme.bgAlt

        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 3; color: section.stateColor }

        ColumnLayout {
            id: now
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.m }
            spacing: Theme.m

            RowLayout {
                Layout.fillWidth: true
                spacing: Theme.m
                Icon { path: Icons.cast; size: 26; color: section.stateColor }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 0
                    PanelLabel { Layout.fillWidth: true; text: CastState.castName; color: Theme.bright; font.bold: true }
                    PanelLabel { Layout.fillWidth: true; text: CastState.connecting ? "connecting…" : CastState.castWhat; color: section.stateColor }
                }
                Btn { text: "Stop"; onClicked: CastState.stop() }
            }
            // the TV's own volume (Chromecast)
            RowLayout {
                visible: CastState.tvVolume >= 0
                Layout.fillWidth: true
                spacing: Theme.m
                IconBtn {
                    icon: Icons.volume(CastState.tvVolume, CastState.tvMuted)
                    tone: CastState.tvMuted ? Theme.bad : Theme.dim
                    onClicked: CastState.toggleTvMute()
                }
                VolumeSlider {
                    Layout.fillWidth: true
                    to: 1
                    value: Math.max(0, CastState.tvVolume)
                    muted: CastState.tvMuted
                    onMoved: v => CastState.setTvVolume(v)
                    onMuteToggled: CastState.toggleTvMute()
                }
                NumberField {
                    value: Math.round(Math.max(0, CastState.tvVolume) * 100)
                    suffix: "%"
                    onCommitted: v => CastState.setTvVolume(v / 100)
                }
            }
            // what the TV shows with an audio cast (switched live)
            RowLayout {
                visible: CastState.castingAudio
                Layout.fillWidth: true
                Switch { text: "Track"; checked: CastState.metadata; onToggled: CastState.metadata = !CastState.metadata }
                Item { Layout.fillWidth: true }
                Switch { text: "Spectrogram"; checked: CastState.spectro; onToggled: CastState.spectro = !CastState.spectro }
            }
        }
    }

    // what to send
    Segmented {
        id: what
        visible: !section.card
        Layout.fillWidth: true
        fill: true
        model: [{ id: "screen", text: "Screen" }, { id: "monitor", text: "Virtual" }, { id: "window", text: "Window" }, { id: "audio", text: "Audio" }]
        current: CastState.mode
        onPicked: id => CastState.setMode(id)
    }
    // which: the audio source (system output or a mixer output), or which screen when there is a choice
    Dropdown {
        visible: !section.card && (CastState.mode === "audio" || (CastState.mode === "screen" && Quickshell.screens.length > 1))
        Layout.fillWidth: true
        items: CastState.mode === "audio"
            ? [{ id: "", text: "System output", icon: Icons.speaker }].concat(AudioState.cfg.outputs.map(o => ({ id: "hypr_out_" + o.id, text: o.name, icon: Icons.mix })))
            : Quickshell.screens.map(s => ({ id: s.name, text: s.name, icon: Icons.display }))
        current: CastState.source
        // a running audio cast moves to the picked channel
        onPicked: id => { if (CastState.mode === "audio") CastState.castHere(id); else CastState.source = id }
    }

    Dropdown {
        visible: !section.card && CastState.mode === "window"
        Layout.fillWidth: true
        items: CastState.windows.map(w => ({ id: w.address, text: w.title, icon: Icons.display }))
        current: CastState.source
        onPicked: id => CastState.source = id
    }
    ColumnLayout {
        visible: !section.card
        Layout.fillWidth: true
        spacing: 0

        ListRow {
            Layout.fillWidth: true
            indent: Theme.s
            endPad: 0   // the refresh button in the column of the dropdown's arrow
            implicitHeight: Theme.control
            heading: true
            text: "Devices"
            detail: CastState.scanning ? "searching…" : CastState.devices.length === 0 ? "none found" : ""
            IconBtn { icon: Icons.rotate; lit: CastState.scanning; implicitWidth: 32; onClicked: CastState.scan() }
        }
        TextField {
            id: filter
            visible: !section.card
            Layout.fillWidth: true
            placeholder: "Device"
            onAccepted: section.castTarget()
        }
        // by index, so a rescan keeps the rows and the focus
        Repeater {
            model: CastState.devices.length
            delegate: ListRow {
                required property int index
                readonly property var dev: CastState.devices[index] || ({ name: "", kind: "", addr: "", video: true })
                readonly property bool active: CastState.castKey === dev.kind + dev.addr
                readonly property bool unpaired: dev.kind === "airplay" && !dev.paired
                readonly property bool audioOnly: section.audioOnly(dev)
                visible: section.card || section.matches(dev)
                color: hot || (section.target && section.target.kind + section.target.addr === dev.kind + dev.addr) ? Theme.raised : "transparent"
                Layout.fillWidth: true
                indent: Theme.s
                endPad: Theme.s
                enabled: active || !audioOnly
                icon: dev.video ? Icons.tv : Icons.speaker
                iconColor: active ? section.stateColor : Theme.dim
                lit: active
                text: dev.name
                detail: active ? (CastState.connecting ? "connecting…" : "casting")
                    : audioOnly ? "audio only" : (unpaired ? "pair · " : "") + (section.kindNames[dev.kind] || "")
                detailColor: active ? section.stateColor : hot ? Theme.text : Theme.dim
                onClicked: active ? CastState.stop() : unpaired ? CastState.pair(dev) : CastState.start(dev)
            }
        }
    }

    // AirPlay pairing: the PIN the device shows
    RowLayout {
        visible: !section.card && CastState.pairing !== null
        Layout.fillWidth: true
        spacing: Theme.s
        PanelLabel {
            Layout.fillWidth: true; wrapMode: Text.Wrap
            text: CastState.pinAsked ? "PIN shown on " + (CastState.pairing ? CastState.pairing.name : "") : "Pairing…"
        }
        TextField {
            id: pin
            visible: CastState.pinAsked
            Layout.preferredWidth: 80
            maxLength: 4
            valid: /^\d*$/.test(text)
            holdsEscape: true
            onVisibleChanged: if (visible) { clear(); focusInput() }
            onAccepted: t => { if (t.length === 4) { CastState.sendPin(t); clear(); what.focusCurrent() } }
            // Escape gives up the pairing, not the whole panel
            onCancelled: { CastState.cancelPair(); what.focusCurrent() }
        }
        IconBtn { icon: Icons.close; onClicked: { CastState.cancelPair(); what.focusCurrent() } }
    }
    PanelLabel {
        visible: !section.card && CastState.status !== ""
        Layout.fillWidth: true; wrapMode: Text.Wrap
        text: CastState.status
        color: Theme.bad
    }
}
