import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts

// Audio panel under the bar (click the volume item, or SUPER+M).
// The System output is always there; every output you add is a speaker and a microphone with its name.
// Each output lists its channels (an app, a microphone or another output): volume per channel, drag the
// handle to change the order, and the chip lowers a channel while any channel above it plays.
Scope {
    id: root

    IpcHandler {
        target: "audio"
        function toggle(): void { AudioState.panelOpen = !AudioState.panelOpen }
    }

    // clicking anywhere else closes the panel
    HyprlandFocusGrab {
        windows: [win]
        active: AudioState.panelOpen
        onCleared: AudioState.panelOpen = false
    }

    PanelWindow {
        id: win
        visible: AudioState.panelOpen
        anchors { top: true; left: BarAnchor.has("audio"); right: !BarAnchor.has("audio") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("audio", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 940
        implicitHeight: Math.min(760, col.implicitHeight + 28)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        readonly property color green: "#a3be8c"
        readonly property color yellow: "#ebcb8b"
        readonly property color red: "#bf616a"
        readonly property color purple: "#b48ead"
        readonly property color card: "#343b49"

        onVisibleChanged: if (visible) { keys.forceActiveFocus(); Qt.callLater(win.focusFirst) }

        // keyboard: arrows move between controls, Enter or Space presses one, sliders take left and right
        function focusFirst() {
            const n = keys.nextItemInFocusChain(true)
            if (n && n !== keys) n.forceActiveFocus()
        }
        function step(item, forward) {
            const n = item.nextItemInFocusChain(forward)
            if (n) n.forceActiveFocus()
        }
        function nav(item, e) {
            if (e.key === Qt.Key_Down || e.key === Qt.Key_Right) { step(item, true); e.accepted = true }
            else if (e.key === Qt.Key_Up || e.key === Qt.Key_Left) { step(item, false); e.accepted = true }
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
        component Small: Label {
            color: Theme.dim
            font.pixelSize: Theme.fontSize - 2
        }
        component Btn: Rectangle {
            id: btn
            property alias text: t.text
            property bool lit: false
            property color tone: Theme.text
            signal clicked
            signal secondary
            implicitWidth: t.implicitWidth + 20
            implicitHeight: 24
            color: lit ? Theme.accent : (m.containsMouse ? Theme.line : Theme.bgAlt)
            border.color: activeFocus ? Theme.bright : "transparent"
            border.width: 1
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(btn)
            Keys.onPressed: e => {
                if (win.activate(e)) { btn.clicked(); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { btn.secondary(); e.accepted = true }
                else win.nav(btn, e)
            }
            Label {
                id: t
                anchors.centerIn: parent
                width: Math.min(implicitWidth, parent.width - 10)
                horizontalAlignment: Text.AlignHCenter
                color: btn.lit ? Theme.bg : btn.tone
            }
            MouseArea {
                id: m
                anchors.fill: parent
                hoverEnabled: true
                acceptedButtons: Qt.LeftButton | Qt.RightButton
                onClicked: mouse => mouse.button === Qt.RightButton ? btn.secondary() : btn.clicked()
            }
        }
        component Entry: Rectangle {
            id: row
            property alias text: l.text
            property bool lit: false
            property bool heading: false
            signal clicked
            Layout.fillWidth: true
            implicitHeight: heading ? 22 : 26
            color: !heading && (m.containsMouse || activeFocus) ? Theme.line : "transparent"
            activeFocusOnTab: !heading
            onActiveFocusChanged: if (activeFocus) win.reveal(row)
            Keys.onPressed: e => {
                if (win.activate(e)) { row.clicked(); e.accepted = true }
                else win.nav(row, e)
            }
            Label {
                id: l
                anchors { left: parent.left; right: parent.right; leftMargin: 8; rightMargin: 8; verticalCenter: parent.verticalCenter }
                color: row.heading ? Theme.dim : (row.lit ? Theme.bright : Theme.text)
                font.bold: row.lit
                font.pixelSize: row.heading ? Theme.fontSize - 2 : Theme.fontSize
            }
            MouseArea { id: m; anchors.fill: parent; hoverEnabled: !row.heading; onClicked: if (!row.heading) row.clicked() }
        }
        // a coloured square or an outlined one, with a letter
        component Glyph: Rectangle {
            id: g
            property string letter: ""
            property color tone: Theme.accent
            property bool outline: false
            property int size: 18
            signal clicked
            implicitWidth: size
            implicitHeight: size
            color: outline ? "transparent" : tone
            border.color: activeFocus ? Theme.bright : tone
            border.width: outline || activeFocus ? 1 : 0
            activeFocusOnTab: clickable
            property bool clickable: false
            onActiveFocusChanged: if (activeFocus) win.reveal(g)
            Keys.onPressed: e => {
                if (win.activate(e)) { g.clicked(); e.accepted = true }
                else win.nav(g, e)
            }
            Label {
                anchors.centerIn: parent
                text: g.letter
                color: g.outline ? g.tone : Theme.bg
                font.bold: true
                font.pixelSize: g.size > 20 ? 15 : 11
            }
            MouseArea { anchors.fill: parent; onClicked: g.clicked() }
        }
        // volume slider (a tick marks 100%) with the live level as a thin strip under it
        component Slider: Item {
            id: sl
            property real value: 0
            property real maxValue: 1.5
            property real meter: 0     // the peak as pipewire reports it: cube root of the amplitude
            // How loud it is: the power average of the peaks over about 300 ms, in dB on a -48..0 scale, like
            // a DAW loudness meter (the peak of a 10 ms frame is about 6 dB above its rms, taken off).
            property real power: 0
            property real shown: 0
            Timer {
                interval: 33; repeat: true; running: sl.power > 1e-12 || sl.meter > 0 || sl.shown > 0
                onTriggered: {
                    let amp = sl.meter * sl.meter * sl.meter
                    sl.power += (amp * amp - sl.power) * 0.1
                    let db = 10 * Math.log(Math.max(sl.power, 1e-12)) / Math.LN10 - 6
                    sl.shown = Math.max(0, Math.min(1, (db + 48) / 48))
                }
            }
            property bool muted: false
            signal moved(real v)
            signal muteKey
            signal removeKey
            signal reorder(int delta)
            Layout.fillWidth: true
            implicitHeight: 18
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(sl)
            // left/right: volume, M: mute, shift+up/down: move the channel, delete: remove it
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Left) { sl.moved(Math.max(0, sl.value - 0.05)); e.accepted = true }
                else if (e.key === Qt.Key_Right) { sl.moved(Math.min(sl.maxValue, sl.value + 0.05)); e.accepted = true }
                else if (e.key === Qt.Key_M) { sl.muteKey(); e.accepted = true }
                else if (e.key === Qt.Key_Delete) { sl.removeKey(); e.accepted = true }
                else if ((e.modifiers & Qt.ShiftModifier) && e.key === Qt.Key_Up) { sl.reorder(-1); e.accepted = true }
                else if ((e.modifiers & Qt.ShiftModifier) && e.key === Qt.Key_Down) { sl.reorder(1); e.accepted = true }
                else win.nav(sl, e)
            }
            function pos(v) { return Math.max(0, Math.min(1, v / maxValue)) }
            Rectangle {
                id: track
                y: 3
                width: parent.width
                height: 6
                color: Theme.bgAlt
                border.color: sl.activeFocus ? Theme.bright : "transparent"
                border.width: 1
                Rectangle { width: parent.width * sl.pos(sl.value); height: parent.height; color: sl.muted ? Theme.dim : Theme.accent }
                Rectangle { x: parent.width * sl.pos(1) - 1; width: 1; height: parent.height; color: Theme.dim }
            }
            Rectangle {
                y: 12
                width: track.width * sl.shown
                height: 3
                color: sl.shown > 0.95 ? win.red : sl.shown > 0.85 ? win.yellow : win.green
            }
            MouseArea {
                anchors.fill: parent
                function at(x) {
                    let v = Math.max(0, Math.min(1, x / width)) * sl.maxValue
                    if (Math.abs(v - 1) < 0.03) v = 1
                    sl.moved(v)
                }
                onPressed: mouse => at(mouse.x)
                onPositionChanged: mouse => { if (pressed) at(mouse.x) }
                onWheel: w => sl.moved(Math.max(0, Math.min(sl.maxValue, sl.value + (w.angleDelta.y > 0 ? 0.05 : -0.05))))
            }
        }
        // a percentage you can click (or press Enter on) and type over, like 75 or 120
        component PctField: Item {
            id: pf
            property real value: 0
            property bool editing: false
            signal typed(real v)
            Layout.preferredWidth: 46
            implicitHeight: 20
            activeFocusOnTab: true
            onActiveFocusChanged: if (activeFocus) win.reveal(pf)
            function begin() { editing = true; inp.text = String(Math.round(value * 100)); inp.forceActiveFocus(); inp.selectAll() }
            function commit() {
                if (!editing) return
                editing = false
                const v = parseFloat(inp.text.replace(",", ".").replace("%", ""))
                if (!isNaN(v)) typed(Math.max(0, Math.min(1.5, v / 100)))
            }
            Keys.onPressed: e => {
                if (pf.editing) return
                if (win.activate(e)) { pf.begin(); e.accepted = true }
                else win.nav(pf, e)
            }
            Label {
                visible: !pf.editing
                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                text: AudioState.percent(pf.value)
                color: pf.activeFocus ? Theme.bright : Theme.text
                font.underline: pf.activeFocus
            }
            MouseArea { anchors.fill: parent; enabled: !pf.editing; onClicked: pf.begin() }
            Rectangle {
                visible: pf.editing
                anchors.fill: parent
                color: Theme.bgAlt
                TextInput {
                    id: inp
                    anchors { fill: parent; leftMargin: 4; rightMargin: 14 }
                    horizontalAlignment: Text.AlignRight
                    verticalAlignment: TextInput.AlignVCenter
                    color: Theme.bright
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize
                    selectByMouse: true
                    inputMethodHints: Qt.ImhFormattedNumbersOnly
                    onAccepted: { pf.commit(); pf.forceActiveFocus() }
                    onActiveFocusChanged: if (!activeFocus) pf.commit()
                    Keys.onEscapePressed: { pf.editing = false; pf.forceActiveFocus() }
                }
                Label { anchors { right: parent.right; rightMargin: 3; verticalCenter: parent.verticalCenter } text: "%"; color: Theme.dim }
            }
        }
        // a small media control
        component Mini: Item {
            id: mb
            property string glyph: ""
            property bool on: true
            signal clicked
            implicitWidth: 20
            implicitHeight: 20
            activeFocusOnTab: true
            opacity: on ? 1 : 0.35
            onActiveFocusChanged: if (activeFocus) win.reveal(mb)
            Keys.onPressed: e => {
                if (win.activate(e)) { if (mb.on) mb.clicked(); e.accepted = true }
                else win.nav(mb, e)
            }
            Rectangle { anchors.fill: parent; color: mm.containsMouse || mb.activeFocus ? Theme.line : "transparent" }
            Label { anchors.centerIn: parent; text: mb.glyph; font.pixelSize: 11; elide: Text.ElideNone }
            MouseArea { id: mm; anchors.fill: parent; hoverEnabled: true; onClicked: if (mb.on) mb.clicked() }
        }
        // master volume of an output: slider, level, percentage
        component Master: RowLayout {
            id: ms
            property real value: 0
            property bool muted: false
            property real meter: 0
            signal moved(real v)
            signal toggled
            Layout.fillWidth: true
            spacing: 8
            StatIcon {
                width: 16; height: 16
                kind: "volume"
                muted: ms.muted
                level: ms.value
                color: ms.muted ? Theme.dim : Theme.text
                MouseArea { anchors.fill: parent; onClicked: ms.toggled() }
            }
            Slider { value: ms.value; muted: ms.muted; meter: ms.meter; onMoved: v => ms.moved(v); onMuteKey: ms.toggled() }
            PctField { value: ms.value; onTyped: v => ms.moved(v) }
        }

        // ---- one channel of an output
        component Chan: Rectangle {
            id: row
            property string oid: ""
            required property int index
            readonly property int cid: AudioState.rows[oid] && index < AudioState.rows[oid].length ? AudioState.rows[oid][index] : -1
            readonly property var ch: AudioState.channelById(oid, cid)
            readonly property var nodes: ch ? AudioState.chNodes(oid, ch) : []
            readonly property real gain: ch ? AudioState.gainOf(ch) : 0
            readonly property bool autoApp: oid === "system" && ch !== null && ch.kind === "app"
            readonly property var entry: ch && ch.kind === "app" ? DesktopEntries.heuristicLookup(ch.key) : null
            readonly property var player: ch && ch.kind === "app" ? AudioState.playerFor(ch.key) : null
            readonly property bool muted: ch ? AudioState.mutedOf(oid, ch) : false
            property real dy: 0
            property bool dragging: false
            property bool editing: false

            Layout.fillWidth: true
            implicitHeight: player ? 46 : 38
            visible: ch !== null
            color: dragging ? Theme.bgAlt : Theme.bg
            opacity: nodes.length === 0 ? 0.55 : 1
            z: dragging ? 5 : 0
            transform: Translate { y: row.dy }

            PwNodePeakMonitor { id: mon; node: row.nodes.length > 0 ? row.nodes[0] : null; enabled: AudioState.panelOpen }

            // what the media player says it is playing, under the program
            Small {
                visible: row.player !== null
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 82; rightMargin: 12; topMargin: 25 }
                text: row.player ? (row.player.trackArtist ? row.player.trackTitle + "  —  " + row.player.trackArtist : row.player.trackTitle) : ""
            }

            RowLayout {
                anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 8; rightMargin: 8 }
                height: row.player ? 34 : 38
                spacing: 10

                // drag to change the order
                Item {
                    Layout.preferredWidth: 14
                    Layout.fillHeight: true
                    Label { anchors.centerIn: parent; text: "≡"; color: Theme.dim }
                    MouseArea {
                        id: grab
                        anchors.fill: parent
                        cursorShape: Qt.SizeVerCursor
                        property real startY: 0
                        onPressed: m => { startY = grab.mapToItem(null, m.x, m.y).y; row.dragging = true }
                        onPositionChanged: m => { if (pressed) row.dy = grab.mapToItem(null, m.x, m.y).y - startY }
                        onReleased: {
                            const steps = Math.round(row.dy / (row.height + 6))
                            row.dy = 0
                            row.dragging = false
                            if (steps !== 0) AudioState.moveChannel(row.oid, row.cid, steps)
                        }
                    }
                }
                Label { text: row.index + 1; color: win.yellow; Layout.preferredWidth: 12 }

                // what it is; click to mute
                Item {
                    Layout.preferredWidth: 18
                    Layout.preferredHeight: 18
                    opacity: row.muted ? 0.35 : 1
                    IconImage {
                        visible: row.ch !== null && row.ch.kind === "app"
                        anchors.fill: parent
                        source: Quickshell.iconPath(row.entry ? row.entry.icon : (row.ch ? row.ch.key.toLowerCase() : ""), "application-x-executable")
                    }
                    Glyph {
                        visible: row.ch !== null && row.ch.kind !== "app"
                        anchors.fill: parent
                        letter: row.ch && row.ch.kind === "mic" ? "M" : (row.ch && row.ch.key === "system" ? "♪" : "◇")
                        tone: row.ch && row.ch.kind === "mic" ? "#88c0d0" : (row.ch && row.ch.key === "system" ? Theme.accent : win.purple)
                        outline: row.ch !== null && row.ch.kind === "out"
                    }
                    MouseArea { anchors.fill: parent; onClicked: if (row.ch) AudioState.toggleMute(row.oid, row.ch) }
                }
                Label {
                    text: row.ch ? AudioState.chLabel(row.ch) : ""
                    color: Theme.bright
                    Layout.preferredWidth: 130
                }
                Slider {
                    value: row.ch ? AudioState.volumeOf(row.oid, row.ch) : 0
                    muted: row.muted
                    meter: mon.peak || 0
                    onMoved: v => { if (row.ch) AudioState.setVolume(row.oid, row.ch, v) }
                    onMuteKey: if (row.ch) AudioState.toggleMute(row.oid, row.ch)
                    onRemoveKey: AudioState.removeChannel(row.oid, row.cid)
                    onReorder: d => AudioState.moveChannel(row.oid, row.cid, d)
                }
                PctField {
                    value: row.ch ? AudioState.volumeOf(row.oid, row.ch) : 0
                    onTyped: v => { if (row.ch) AudioState.setVolume(row.oid, row.ch, v) }
                }

                // media controls, for programs that have a player
                Item {
                    Layout.preferredWidth: 66
                    Layout.fillHeight: true
                    Row {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 2
                        visible: row.player !== null
                        Mini { glyph: "\uf048"; on: row.player !== null && row.player.canGoPrevious; onClicked: row.player.previous() }
                        Mini { glyph: row.player !== null && row.player.isPlaying ? "\uf04c" : "\uf04b"; on: row.player !== null && row.player.canTogglePlaying; onClicked: row.player.togglePlaying() }
                        Mini { glyph: "\uf051"; on: row.player !== null && row.player.canGoNext; onClicked: row.player.next() }
                    }
                }

                // ducking: the first channel never lowers; click to type the amount in % (0 is off), wheel to nudge, right click for off
                Item {
                    Layout.preferredWidth: 190
                    Layout.fillHeight: true
                    RowLayout {
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: 6
                        visible: row.index > 0
                        Item {
                            implicitWidth: duckBtn.visible ? duckBtn.implicitWidth : duckEdit.implicitWidth
                            implicitHeight: 20
                            Btn {
                                id: duckBtn
                                visible: !row.editing
                                implicitHeight: 20
                                text: row.ch && row.ch.duck > 0 ? "lowers " + row.ch.duck + "%" : "ducking off"
                                color: row.ch && row.ch.duck > 0 ? win.yellow : Theme.bgAlt
                                tone: row.ch && row.ch.duck > 0 ? Theme.bg : Theme.dim
                                onClicked: { row.editing = true; duckIn.text = row.ch && row.ch.duck > 0 ? String(row.ch.duck) : ""; duckIn.forceActiveFocus() }
                                onSecondary: if (row.ch) AudioState.setChannel(row.oid, row.cid, { duck: 0 })
                            }
                            // the wheel nudges the amount by 5%
                            MouseArea {
                                anchors.fill: parent
                                visible: !row.editing
                                acceptedButtons: Qt.NoButton
                                onWheel: w => {
                                    if (!row.ch) return
                                    const d = Math.max(0, Math.min(100, row.ch.duck + (w.angleDelta.y > 0 ? 5 : -5)))
                                    AudioState.setChannel(row.oid, row.cid, { duck: d })
                                }
                            }
                            // type any amount; empty or 0 turns it off
                            Rectangle {
                                id: duckEdit
                                visible: row.editing
                                implicitWidth: 96
                                implicitHeight: 20
                                color: win.yellow
                                Row {
                                    anchors.centerIn: parent
                                    spacing: 4
                                    Label { text: "lowers"; color: Theme.bg }
                                    TextInput {
                                        id: duckIn
                                        width: 28
                                        color: Theme.bg
                                        font.family: Theme.font
                                        font.pixelSize: Theme.fontSize
                                        font.bold: true
                                        selectByMouse: true
                                        inputMethodHints: Qt.ImhFormattedNumbersOnly
                                        function commit() {
                                            if (!row.editing) return
                                            row.editing = false
                                            const v = parseFloat(text.replace(",", "."))
                                            AudioState.setChannel(row.oid, row.cid, { duck: isNaN(v) ? 0 : Math.max(0, Math.min(100, Math.round(v))) })
                                        }
                                        onAccepted: commit()
                                        onActiveFocusChanged: if (!activeFocus) commit()
                                        Keys.onEscapePressed: row.editing = false
                                    }
                                    Label { text: "%"; color: Theme.bg }
                                }
                            }
                        }
                        Small { visible: row.gain > 0.5; text: "now −" + Math.round(row.gain) + "%"; color: win.yellow }
                    }
                }
                Item {
                    id: rm
                    Layout.preferredWidth: 14
                    Layout.fillHeight: true
                    activeFocusOnTab: true
                    onActiveFocusChanged: if (activeFocus) win.reveal(rm)
                    Keys.onPressed: e => {
                        if (win.activate(e)) { AudioState.removeChannel(row.oid, row.cid); e.accepted = true }
                        else win.nav(rm, e)
                    }
                    Label { anchors.centerIn: parent; text: "×"; color: rm.activeFocus ? Theme.bright : Theme.dim }
                    MouseArea { anchors.fill: parent; onClicked: AudioState.removeChannel(row.oid, row.cid) }
                }
            }
        }

        // ---- one output: the system output, or a virtual one
        component Card: Rectangle {
            id: card
            property string oid: ""
            readonly property var o: AudioState.outById(oid)
            readonly property bool system: oid === "system"
            readonly property var sink: (system ? AudioState.defaultSink : AudioState.byName["hypr_out_" + oid]) || null
            readonly property int count: AudioState.rows[oid] ? AudioState.rows[oid].length : 0
            readonly property bool rootOpen: AudioState.menu === oid + ":root" || AudioState.menu === oid + ":apps"
            property bool confirm: false

            Layout.fillWidth: true
            implicitHeight: body.implicitHeight + 24
            visible: o !== null && oid === col.cur
            color: win.card
            border.color: system ? Theme.line : win.purple
            border.width: 1

            PwNodePeakMonitor { id: mon; node: card.sink; enabled: AudioState.panelOpen }

            ColumnLayout {
                id: body
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 8

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    Glyph {
                        size: 28
                        clickable: true
                        letter: card.system ? "♪" : "◇"
                        tone: card.system ? Theme.accent : win.purple
                        onClicked: AudioState.menu = card.rootOpen ? "" : card.oid + ":root"
                    }
                    ColumnLayout {
                        Layout.preferredWidth: 210
                        spacing: 0
                        Label { text: card.o ? card.o.name : ""; color: Theme.bright; font.bold: true; Layout.fillWidth: true }
                        Label {
                            visible: card.system
                            text: "plays on  " + (AudioState.defaultSink ? AudioState.deviceLabel(AudioState.defaultSink) : "nothing") + "  ▾"
                            color: Theme.accent
                            font.pixelSize: Theme.fontSize - 2
                            Layout.fillWidth: true
                            MouseArea { anchors.fill: parent; onClicked: AudioState.menu = card.rootOpen ? "" : "system:root" }
                        }
                    }
                    Master {
                        value: card.system ? (card.sink && card.sink.audio ? card.sink.audio.volume : 0) : (card.o ? card.o.volume : 1)
                        muted: card.system ? (card.sink && card.sink.audio ? card.sink.audio.muted : false) : (card.o ? card.o.muted : false)
                        meter: mon.peak || 0
                        onMoved: v => {
                            if (card.system) { if (card.sink && card.sink.audio) card.sink.audio.volume = v }
                            else AudioState.setOutput(card.oid, { volume: v })
                        }
                        onToggled: {
                            if (card.system) { if (card.sink && card.sink.audio) card.sink.audio.muted = !card.sink.audio.muted }
                            else AudioState.setOutput(card.oid, { muted: !card.o.muted })
                        }
                    }
                    Btn {
                        text: card.o && card.o.ducking ? "ducking on" : "ducking off"
                        tone: card.o && card.o.ducking ? win.yellow : Theme.dim
                        onClicked: AudioState.setOutput(card.oid, { ducking: !card.o.ducking })
                    }
                }

                // play this output anywhere on the network (Chromecast, AirPlay, DLNA); the programs in it go quiet here meanwhile
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 8
                    readonly property string src: card.system ? "" : "hypr_out_" + card.oid
                    readonly property bool mine: CastState.casting && CastState.castSource === "audio:" + src
                    Label {
                        Layout.fillWidth: true
                        text: parent.mine ? "playing on  " + CastState.castName : "plays on this computer"
                        color: parent.mine ? win.green : Theme.dim
                        elide: Text.ElideRight
                    }
                    // a cast is running to some device from another channel: one click moves it to this channel
                    Btn {
                        visible: !parent.mine && CastState.casting && CastState.mode === "audio" && CastState.castSource.startsWith("audio:")
                        text: "cast here  →  " + CastState.castName
                        lit: true
                        onClicked: CastState.castHere(parent.src)
                    }
                    Btn {
                        visible: parent.mine
                        text: "stop"
                        tone: win.red
                        onClicked: CastState.stop()
                    }
                    Btn {
                        text: "now playing  " + (CastState.metadata ? "on" : "off")
                        lit: CastState.metadata
                        onClicked: CastState.metadata = !CastState.metadata
                    }
                    Btn {
                        text: "spectrogram  " + (CastState.spectro ? "on" : "off")
                        lit: CastState.spectro
                        onClicked: CastState.spectro = !CastState.spectro
                    }
                    Btn {
                        text: "play on…  ▾"
                        lit: AudioState.menu === card.oid + ":cast"
                        onClicked: AudioState.menu = AudioState.menu === card.oid + ":cast" ? "" : card.oid + ":cast"
                    }
                }
                ColumnLayout {
                    visible: AudioState.menu === card.oid + ":cast"
                    Layout.fillWidth: true
                    spacing: 0
                    Label { visible: CastState.groups.length === 0; text: CastState.scanning ? "looking for devices…" : "no devices found"; color: Theme.dim; leftPadding: 8; topPadding: 4; bottomPadding: 4 }
                    Repeater {
                        model: AudioState.menu === card.oid + ":cast" ? CastState.groups : []
                        delegate: Rectangle {
                            id: devRow
                            required property var modelData
                            Layout.fillWidth: true
                            implicitHeight: 30
                            color: Theme.bgAlt
                            RowLayout {
                                anchors { fill: parent; leftMargin: 10; rightMargin: 6 }
                                spacing: 6
                                Label { text: devRow.modelData.name; color: Theme.text; Layout.fillWidth: true; elide: Text.ElideRight }
                                Repeater {
                                    // AirPlay devices that are not paired yet are paired in the display panel's Cast tab
                                    model: devRow.modelData.devs.filter(d => d.kind !== "airplay" || d.paired)
                                    delegate: Btn {
                                        required property var modelData
                                        text: ({ chromecast: "Chromecast", airplay: "AirPlay", dlna: "DLNA" })[modelData.kind]
                                        onClicked: {
                                            CastState.mode = "audio"; CastState.source = card.system ? "" : "hypr_out_" + card.oid
                                            CastState.start(modelData)
                                            AudioState.menu = ""
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
                Label { visible: CastState.status !== "" && !CastState.casting; text: CastState.status; color: win.red; wrapMode: Text.Wrap; Layout.fillWidth: true; font.pixelSize: Theme.fontSize - 2 }

                // click the icon: which device it plays on (system output), or its name, who uses it as a mic, remove
                ColumnLayout {
                    visible: card.rootOpen
                    Layout.fillWidth: true
                    spacing: 6

                    Repeater {
                        model: card.system && card.rootOpen ? AudioState.sinks : []
                        delegate: Entry {
                            required property var modelData
                            text: AudioState.deviceLabel(modelData)
                            lit: AudioState.defaultSink === modelData
                            onClicked: { AudioState.setDefaultSink(modelData); AudioState.menu = "" }
                        }
                    }

                    Repeater {
                        model: card.system && card.rootOpen ? AudioState.profiles : []
                        delegate: Entry {
                            required property var modelData
                            text: modelData.label
                            lit: modelData.active
                            onClicked: { AudioState.setProfile(modelData); AudioState.menu = "" }
                        }
                    }

                    RowLayout {
                        visible: !card.system
                        Layout.fillWidth: true
                        spacing: 8
                        Small { text: "name" }
                        Rectangle {
                            Layout.preferredWidth: 240
                            implicitHeight: 24
                            color: Theme.bgAlt
                            TextInput {
                                id: nameIn
                                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                verticalAlignment: TextInput.AlignVCenter
                                color: Theme.bright
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                                selectByMouse: true
                                clip: true
                                text: card.o ? card.o.name : ""
                                onAccepted: AudioState.renameOutput(card.oid, text)
                                onEditingFinished: AudioState.renameOutput(card.oid, text)
                            }
                        }
                        Item { Layout.fillWidth: true }
                        Btn {
                            text: card.confirm ? "remove it?" : "remove"
                            tone: win.red
                            onClicked: { if (card.confirm) { AudioState.menu = ""; AudioState.removeOutput(card.oid) } else card.confirm = true }
                        }
                    }
                    Flow {
                        visible: !card.system
                        Layout.fillWidth: true
                        spacing: 6
                        Small { text: "mic of"; height: 24; verticalAlignment: Text.AlignVCenter }
                        Repeater {
                            model: !card.system && card.rootOpen ? AudioState.micUsers(card.oid) : []
                            delegate: Btn {
                                required property var modelData
                                text: AudioState.appName(modelData) + "  ×"
                                lit: true
                                onClicked: AudioState.route(modelData, null)
                            }
                        }
                        Btn {
                            text: "+ app"
                            lit: AudioState.menu === card.oid + ":apps"
                            onClicked: AudioState.menu = AudioState.menu === card.oid + ":apps" ? card.oid + ":root" : card.oid + ":apps"
                        }
                    }
                    Repeater {
                        model: !card.system && AudioState.menu === card.oid + ":apps" ? AudioState.captures.map(n => ({ node: n, oid: card.oid })) : []
                        delegate: Entry {
                            required property var modelData
                            text: AudioState.appName(modelData.node)
                            onClicked: {
                                AudioState.route(modelData.node, AudioState.byName["hypr_out_" + modelData.oid + "_mic"])
                                AudioState.menu = ""
                            }
                        }
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    // who wins
                    Item {
                        visible: card.count > 1
                        Layout.preferredWidth: 44
                        Layout.fillHeight: true
                        Small { id: winsLabel; anchors { top: parent.top; horizontalCenter: parent.horizontalCenter; topMargin: 4 } text: "wins"; color: win.yellow }
                        Rectangle { anchors { top: winsLabel.bottom; bottom: arrow.top; horizontalCenter: parent.horizontalCenter; topMargin: 4; bottomMargin: 4 } width: 1; color: win.yellow }
                        Small { id: arrow; anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter; bottomMargin: 30 } text: "▼"; color: win.yellow }
                    }
                    ColumnLayout {
                        id: rowsCol
                        property string oid: card.oid
                        Layout.fillWidth: true
                        spacing: 6
                        Repeater {
                            model: card.count
                            delegate: Chan { oid: parent.oid }
                        }
                        RowLayout {
                            Layout.fillWidth: true
                            Btn {
                                text: "+ add channel"
                                lit: AudioState.menu === card.oid + ":add"
                                onClicked: AudioState.menu = AudioState.menu === card.oid + ":add" ? "" : card.oid + ":add"
                            }
                        }
                        ColumnLayout {
                            visible: AudioState.menu === card.oid + ":add"
                            Layout.fillWidth: true
                            Layout.maximumWidth: 360
                            spacing: 0
                            Repeater {
                                model: AudioState.menu === card.oid + ":add" ? AudioState.addOptions(card.oid) : []
                                delegate: Entry {
                                    required property var modelData
                                    heading: modelData.heading !== undefined
                                    text: heading ? modelData.heading : modelData.label
                                    onClicked: {
                                        AudioState.addChannel(modelData.oid, modelData.kind, modelData.key)
                                        AudioState.menu = ""
                                    }
                                }
                            }
                        }
                    }
                }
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
                Keys.onEscapePressed: AudioState.panelOpen = false
                Keys.onPressed: e => { if (e.key === Qt.Key_Down || e.key === Qt.Key_Up || e.key === Qt.Key_Left || e.key === Qt.Key_Right) { win.focusFirst(); e.accepted = true } }

                Flickable {
                    anchors { fill: parent; margins: 14 }
                    contentHeight: col.implicitHeight
                    clip: true
                    boundsBehavior: Flickable.StopAtBounds

                    ColumnLayout {
                        id: col
                        property bool editDefault: false
                        property string tab: "system"      // the output shown
                        readonly property string cur: AudioState.outIds.includes(tab) ? tab : "system"
                        width: parent.width
                        spacing: 12

                        // header: the default microphone, and whether anything is coming in
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 12
                            Label { text: "Outputs"; color: Theme.bright; font.bold: true; font.pixelSize: 15; Layout.fillWidth: true }
                            // the amount new channels are lowered by (0 is off); click to type
                            Item {
                                implicitWidth: ddBtn.visible ? ddBtn.implicitWidth : ddEdit.implicitWidth
                                implicitHeight: 24
                                Btn {
                                    id: ddBtn
                                    visible: !col.editDefault
                                    text: "ducking by default  " + (AudioState.cfg.duckDefault === undefined ? 50 : AudioState.cfg.duckDefault) + "%"
                                    onClicked: { col.editDefault = true; ddIn.text = String(AudioState.cfg.duckDefault === undefined ? 50 : AudioState.cfg.duckDefault); ddIn.forceActiveFocus() }
                                }
                                Rectangle {
                                    id: ddEdit
                                    visible: col.editDefault
                                    implicitWidth: 190
                                    implicitHeight: 24
                                    color: Theme.bgAlt
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: 6
                                        Label { text: "ducking by default"; color: Theme.dim }
                                        TextInput {
                                            id: ddIn
                                            width: 30
                                            color: Theme.bright
                                            font.family: Theme.font
                                            font.pixelSize: Theme.fontSize
                                            selectByMouse: true
                                            function commit() {
                                                if (!col.editDefault) return
                                                col.editDefault = false
                                                const v = parseFloat(text.replace(",", "."))
                                                if (!isNaN(v)) AudioState.setDuckDefault(Math.round(v))
                                            }
                                            onAccepted: commit()
                                            onActiveFocusChanged: if (!activeFocus) commit()
                                            Keys.onEscapePressed: col.editDefault = false
                                        }
                                        Label { text: "%"; color: Theme.dim }
                                    }
                                }
                            }
                            Small { text: "my mic" }
                            Btn {
                                text: (AudioState.defaultSource ? AudioState.deviceLabel(AudioState.defaultSource) : "none") + "  ▾"
                                lit: AudioState.menu === "mic"
                                onClicked: AudioState.menu = AudioState.menu === "mic" ? "" : "mic"
                            }
                            Rectangle { width: 8; height: 8; radius: 4; color: AudioState.speaking ? win.green : Theme.line }
                            Label { text: AudioState.speaking ? "you're talking" : "quiet"; color: AudioState.speaking ? win.green : Theme.dim }
                        }
                        ColumnLayout {
                            visible: AudioState.menu === "mic"
                            Layout.fillWidth: true
                            spacing: 0
                            Repeater {
                                model: AudioState.menu === "mic" ? AudioState.sources : []
                                delegate: Entry {
                                    required property var modelData
                                    text: AudioState.deviceLabel(modelData)
                                    lit: AudioState.defaultSource === modelData
                                    onClicked: { AudioState.setDefaultSource(modelData); AudioState.menu = "" }
                                }
                            }
                        }
                        Rectangle { Layout.fillWidth: true; height: 1; color: Theme.line }

                        // one tab per output (the system output and your virtual ones)
                        Flow {
                            Layout.fillWidth: true
                            spacing: 6
                            Repeater {
                                model: AudioState.outIds
                                delegate: Btn {
                                    required property string modelData
                                    readonly property var out: AudioState.outById(modelData)
                                    text: (modelData === "system" ? "System" : (out ? out.name : "")) + (CastState.casting && CastState.castOid === (modelData === "system" ? "" : modelData) && CastState.castSource.startsWith("audio:") ? "  ▶" : "")
                                    lit: col.cur === modelData
                                    onClicked: { col.tab = modelData; AudioState.menu = "" }
                                }
                            }
                            // add a virtual output: just a name
                            Btn { visible: AudioState.menu !== "new"; text: "+  add output"; tone: Theme.dim; onClicked: AudioState.menu = "new" }
                            Rectangle {
                                visible: AudioState.menu === "new"
                                implicitWidth: 170
                                implicitHeight: 24
                                color: Theme.bgAlt
                                border.color: Theme.accent
                                border.width: 1
                                TextInput {
                                    id: newName
                                    anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                                    verticalAlignment: TextInput.AlignVCenter
                                    color: Theme.bright
                                    font.family: Theme.font
                                    font.pixelSize: Theme.fontSize
                                    selectByMouse: true
                                    clip: true
                                    onVisibleChanged: if (visible) { text = ""; forceActiveFocus() }
                                    onAccepted: { AudioState.addOutput(text); AudioState.menu = "" }
                                    Keys.onEscapePressed: AudioState.menu = ""
                                }
                            }
                            Btn { visible: AudioState.menu === "new"; text: "add"; lit: true; onClicked: { AudioState.addOutput(newName.text); AudioState.menu = "" } }
                            Btn { visible: AudioState.menu === "new"; text: "cancel"; tone: Theme.dim; onClicked: AudioState.menu = "" }
                        }

                        Repeater {
                            model: AudioState.outIds.length
                            delegate: Card {
                                required property int index
                                oid: AudioState.outIds[index]
                            }
                        }
                    }
                }
            }
        }
    }
}
