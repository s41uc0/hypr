import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick
import QtQuick.Layouts
import "controls"

// The mixer under the bar (click the volume item, or SUPER+M).
// The System output is always there; every output you add is a speaker and a microphone with its name.
// A tab per output. Each output lists its channels (an app, a microphone or another output): drag the handle
// to change the order, and a channel can be lowered while any channel above it plays (ducking).
// Keys: in a channel Up/Down go to the same control of the next one, M mutes, Delete removes (Ctrl+Z puts it
// back), Shift+Up/Down move it (on the handle plain Up/Down do).
Scope {
    id: root

    IpcHandler {
        target: "audio"
        function toggle(): void { AudioState.panelOpen = !AudioState.panelOpen }
    }

    Panel {
        id: win
        anchorName: "audio"
        open: AudioState.panelOpen
        onDismissed: AudioState.panelOpen = false
        onOpened: view.focusTab()
        padding: Theme.l
        implicitWidth: Math.min(960, (screen ? screen.width : 1280) - 12)
        implicitHeight: Math.min((screen ? screen.height : 800) - Theme.barHeight - 10, col.implicitHeight + toast.height + 2 * padding)

        component Label: Text {
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            elide: Text.ElideRight
        }

        // the icon of an output's device
        function deviceIcon(n) {
            const s = n ? (n.name + " " + AudioState.deviceLabel(n)).toLowerCase() : ""
            return /bluez|head/.test(s) ? Icons.headphones : /hdmi/.test(s) ? Icons.tv : Icons.speaker
        }

        // ---- one channel of the shown output -------------------------------------------------------------
        component Chan: Rectangle {
            id: row
            required property int index
            required property int cid
            readonly property string oid: view.cur
            readonly property var ch: AudioState.channelById(oid, cid)
            readonly property var nodes: ch ? AudioState.chNodes(oid, ch) : []
            readonly property real lowered: ch ? AudioState.gainOf(ch) : 0
            readonly property bool ducked: lowered > 3
            readonly property var entry: ch && ch.kind === "app" ? DesktopEntries.heuristicLookup(ch.key) : null
            readonly property var player: ch && ch.kind === "app" ? AudioState.playerFor(ch.key) : null
            readonly property bool muted: ch ? AudioState.mutedOf(oid, ch) : false
            readonly property string label: ch ? AudioState.chLabel(ch) : ""
            readonly property bool dragging: view.dragFrom === index
            // where it is drawn while another one is dragged past it
            readonly property int slot: view.dragFrom < 0 || dragging ? index
                : index > view.dragFrom && index <= view.dragTo ? index - 1
                : index < view.dragFrom && index >= view.dragTo ? index + 1 : index

            width: list.width
            height: Theme.channelRow
            y: dragging ? view.dragY : slot * view.pitch
            z: dragging ? 5 : 0
            Behavior on y { enabled: !row.dragging; NumberAnimation { duration: Theme.moveMs; easing.type: Easing.OutCubic } }
            color: dragging ? Theme.card : Theme.bg
            border.width: dragging ? 1 : 0
            border.color: Theme.accent
            opacity: nodes.length === 0 ? 0.6 : 1

            PwNodePeakMonitor { id: mon; node: row.nodes.length > 0 ? row.nodes[0] : null; enabled: AudioState.panelOpen }

            function volume(v) { if (ch) AudioState.setVolume(oid, ch, v) }
            function mute() { if (ch) AudioState.toggleMute(oid, ch) }
            function move(d) { view.dragFrom = -1; AudioState.moveChannel(oid, cid, d) }
            function remove() {
                view.focusRow(index < list.count - 1 ? index + 1 : index - 1)
                AudioState.removeChannel(oid, cid)
            }
            // the controls, by column: Up and Down keep to one
            readonly property var columns: [handle, muteBtn, slider, volField, prevBtn, playBtn, nextBtn, duckField, removeBtn]
            function focusColumn(i) {
                const c = columns[i]
                if (c && c.visible && c.enabled) c.forceActiveFocus()
                else slider.forceActiveFocus()
            }

            // keys the focused control did not use
            Keys.onPressed: e => {
                const up = e.key === Qt.Key_Up, down = e.key === Qt.Key_Down
                if ((up || down) && (e.modifiers & Qt.ShiftModifier)) row.move(up ? -1 : 1)
                else if (up || down) {
                    const at = columns.findIndex(c => c.activeFocus)
                    view.focusRow(row.index + (up ? -1 : 1), at)
                } else if (e.key === Qt.Key_M && !(e.modifiers & Qt.ControlModifier)) row.mute()
                else if (e.key === Qt.Key_Delete) { if (!e.isAutoRepeat) row.remove() }
                else return
                e.accepted = true
            }

            RowLayout {
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                spacing: Theme.m

                IconBtn {
                    id: handle
                    Keys.onDeletePressed: e => { if (!e.isAutoRepeat) row.remove() }
                    icon: Icons.grip
                    filled: true
                    iconSize: 14
                    Keys.onPressed: e => {
                        if (e.modifiers !== Qt.NoModifier || (e.key !== Qt.Key_Up && e.key !== Qt.Key_Down)) return
                        row.move(e.key === Qt.Key_Up ? -1 : 1)
                        e.accepted = true
                    }
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: pressed ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                        preventStealing: true
                        property real startY: 0
                        property real startRow: 0
                        onPressed: m => {
                            handle.forceActiveFocus()
                            startY = mapToItem(list, m.x, m.y).y
                            startRow = row.index * view.pitch
                            view.dragY = startRow
                            view.dragTo = row.index
                            view.dragFrom = row.index
                        }
                        onPositionChanged: m => {
                            if (!row.dragging) return
                            const y = startRow + mapToItem(list, m.x, m.y).y - startY
                            view.dragY = Math.max(-8, Math.min((list.count - 1) * view.pitch + 8, y))
                            view.dragTo = Math.max(0, Math.min(list.count - 1, Math.round(view.dragY / view.pitch)))
                        }
                        onReleased: {
                            if (!row.dragging) return     // the list changed under the drag
                            const d = view.dragTo - view.dragFrom
                            view.dragFrom = -1
                            if (d !== 0) AudioState.moveChannel(row.oid, row.cid, d)
                        }
                        onCanceled: view.dragFrom = -1
                    }
                }
                Label { text: row.index + 1; color: Theme.dim; horizontalAlignment: Text.AlignRight; Layout.preferredWidth: 14 }

                Rectangle {
                    Layout.preferredWidth: 24
                    Layout.preferredHeight: 24
                    color: AudioState.appColor(row.label)
                    opacity: row.ducked ? 0.5 : 1
                    MonoIcon {
                        visible: row.ch !== null && row.ch.kind === "app"
                        anchors.centerIn: parent
                        size: 16
                        color: Theme.accentInk
                        name: row.entry ? row.entry.icon : (row.ch ? row.ch.key.toLowerCase() : "")
                    }
                    Icon {
                        visible: row.ch !== null && row.ch.kind !== "app"
                        anchors.centerIn: parent
                        size: 15
                        stroke: 2.4
                        color: Theme.accentInk
                        path: !row.ch ? "" : row.ch.kind === "mic" ? Icons.mic : row.ch.key === "system" ? Icons.volumeHigh : Icons.mix
                    }
                }
                Column {
                    Layout.preferredWidth: 150
                    Layout.maximumWidth: 150
                    opacity: row.ducked ? 0.6 : 1
                    Label {
                        width: 150
                        text: row.label
                        color: row.nodes.length === 0 || (row.player !== null && !row.player.isPlaying) ? Theme.dim : Theme.bright
                    }
                    Label {
                        width: 150
                        visible: text !== ""
                        text: !row.player || !row.player.trackTitle ? ""
                            : row.player.trackArtist ? row.player.trackTitle + "  —  " + row.player.trackArtist : row.player.trackTitle
                        color: Theme.dim
                        font.pixelSize: Theme.fontSmall
                    }
                }

                IconBtn {
                    id: muteBtn
                    implicitWidth: 32
                    iconSize: 17
                    icon: Icons.volume(slider.value, row.muted)
                    tone: row.muted ? Theme.bad : Theme.text
                    hoverTone: row.muted ? Theme.bad : Theme.bright
                    onClicked: row.mute()
                    Keys.onDeletePressed: e => { if (!e.isAutoRepeat) row.remove() }
                }
                VolumeSlider {
                    id: slider
                    Layout.fillWidth: true
                    Layout.minimumWidth: 60
                    value: row.ch ? AudioState.volumeOf(row.oid, row.ch) : 0
                    gain: 1 - row.lowered / 100
                    muted: row.muted
                    peak: mon.peak || 0
                    onMoved: v => row.volume(v)
                    onMuteToggled: row.mute()
                }
                NumberField {
                    id: volField
                    Layout.preferredWidth: 74
                    suffix: "%"
                    to: Math.round(Theme.volumeMax * 100)
                    value: slider.value * 100
                    onCommitted: v => row.volume(v / 100)
                }

                // media controls, for programs that have a player
                Item {
                    Layout.preferredWidth: 82
                    Layout.preferredHeight: 30
                    Row {
                        spacing: 2
                        visible: row.player !== null
                        IconBtn { id: prevBtn; Keys.onDeletePressed: e => { if (!e.isAutoRepeat) row.remove() }; icon: Icons.prev; filled: true; iconSize: 13; enabled: row.player !== null && row.player.canGoPrevious; onClicked: row.player.previous() }
                        IconBtn { id: playBtn; Keys.onDeletePressed: e => { if (!e.isAutoRepeat) row.remove() }; icon: row.player !== null && row.player.isPlaying ? Icons.pause : Icons.play; filled: true; iconSize: 14; tone: Theme.bright; enabled: row.player !== null && row.player.canTogglePlaying; onClicked: row.player.togglePlaying() }
                        IconBtn { id: nextBtn; Keys.onDeletePressed: e => { if (!e.isAutoRepeat) row.remove() }; icon: Icons.next; filled: true; iconSize: 13; enabled: row.player !== null && row.player.canGoNext; onClicked: row.player.next() }
                    }
                }

                // ducking: the first channel never lowers
                Item {
                    Layout.preferredWidth: 118
                    Layout.preferredHeight: Theme.control
                    NumberField {
                        id: duckField
                        width: parent.width
                        visible: row.index > 0 && view.out !== null && view.out.ducking
                        prefix: "lower"
                        suffix: "%"
                        zeroDim: true
                        value: row.ch ? row.ch.duck : 0
                        onCommitted: v => AudioState.setChannel(row.oid, row.cid, { duck: v })
                        // lowering right now
                        Rectangle { anchors.fill: parent; visible: row.ducked; color: Theme.change; opacity: 0.18 }
                        Rectangle { anchors.bottom: parent.bottom; width: parent.width; height: 4; visible: row.ducked; color: Theme.change }
                    }
                }

                IconBtn {
                    id: removeBtn
                    icon: Icons.close
                    iconSize: 13
                    onClicked: row.remove()
                    onSecondary: row.remove()
                }
            }
        }

        Item {
            id: view
            anchors.fill: parent

            readonly property string cur: AudioState.outIds.includes(AudioState.tab) ? AudioState.tab : "system"
            readonly property var out: AudioState.outById(cur)
            readonly property bool system: cur === "system"
            readonly property var sink: (system ? AudioState.defaultSink : AudioState.byName["hypr_out_" + cur]) || null
            // what casting calls this output
            readonly property string src: system ? "" : "hypr_out_" + cur
            readonly property bool casting: CastState.casting && CastState.castSource === "audio:" + src
            readonly property bool connecting: casting && CastState.preparing
            readonly property real volume: system ? (sink && sink.audio ? sink.audio.volume : 0) : (out && out.volume !== undefined ? out.volume : 1)
            readonly property bool muted: system ? (sink && sink.audio ? sink.audio.muted : false) : !!(out && out.muted)
            property bool adding: false
            // the channel being dragged
            property int dragFrom: -1
            property int dragTo: -1
            property real dragY: 0
            readonly property int pitch: Theme.channelRow + Theme.s

            function setVolume(v) {
                if (system) { if (sink && sink.audio) sink.audio.volume = v }
                else AudioState.setOutput(cur, { volume: v })
            }
            function toggleMute() {
                if (system) { if (sink && sink.audio) sink.audio.muted = !sink.audio.muted }
                else AudioState.setOutput(cur, { muted: !out.muted })
            }

            function focusTab() {
                const t = tabs.itemAt(AudioState.outIds.indexOf(cur))
                if (t) t.forceActiveFocus()
            }
            // past the ends: the output's volume above, "Add channel" below
            function focusRow(i, column) {
                if (i < 0) head.forceActiveFocus()
                else if (i >= list.count) add.forceActiveFocus()
                else list.itemAt(i).focusColumn(column === undefined || column < 0 ? 2 : column)
            }

            function addOutput(name) {
                if (name.trim() === "") return
                AudioState.addOutput(name)
                AudioState.tab = AudioState.cfg.outputs[AudioState.cfg.outputs.length - 1].id
            }

            // ---- the channels, by id: a row keeps its item when the order changes, so it glides
            ListModel { id: chanIds }
            property string shown: ""
            function sync() {
                const want = AudioState.rows[cur] || []
                dragFrom = -1
                if (shown !== cur) { chanIds.clear(); shown = cur }
                for (let i = chanIds.count - 1; i >= 0; i--) if (!want.includes(chanIds.get(i).cid)) chanIds.remove(i)
                for (let i = 0; i < want.length; i++) {
                    let j = i
                    while (j < chanIds.count && chanIds.get(j).cid !== want[i]) j++
                    if (j === chanIds.count) chanIds.insert(i, { cid: want[i] })
                    else if (j !== i) chanIds.move(j, i, 1)
                }
            }
            onCurChanged: sync()
            Component.onCompleted: sync()
            Connections { target: AudioState; function onRowsChanged() { view.sync() } }

            Keys.onPressed: e => {
                if (e.key === Qt.Key_Z && (e.modifiers & Qt.ControlModifier) && AudioState.removed) { AudioState.restoreRemoved(); e.accepted = true }
            }

            Flickable {
                anchors { left: parent.left; right: parent.right; top: parent.top; bottom: toast.top }
                contentHeight: col.implicitHeight
                interactive: contentHeight > height + 1
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: col
                    width: parent.width
                    spacing: Theme.m

                    // ---- a tab per output, and the microphone
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: Theme.xl

                        Flow {
                            Layout.fillWidth: true
                            spacing: Theme.s
                            Repeater {
                                id: tabs
                                model: AudioState.outIds.length
                                delegate: Btn {
                                    required property int index
                                    readonly property string oid: AudioState.outIds[index] || "system"
                                    readonly property var o: AudioState.outById(oid)
                                    text: oid === "system" ? "System" : (o ? o.name : "")
                                    trailingIcon: CastState.casting && CastState.castSource === "audio:" + (oid === "system" ? "" : "hypr_out_" + oid) ? Icons.cast : ""
                                    lit: view.cur === oid
                                    onClicked: AudioState.tab = oid
                                }
                            }
                            // add a virtual output: the + turns into its name
                            Btn {
                                id: plus
                                visible: !view.adding
                                square: true
                                icon: Icons.plus
                                onClicked: { view.adding = true; newName.clear(); Qt.callLater(newName.focusInput) }
                            }
                            TextField {
                                id: newName
                                visible: view.adding
                                width: 190
                                prefix: "name"
                                maxLength: 32
                                holdsEscape: true
                                onAccepted: t => { view.addOutput(t); view.adding = false; view.focusTab() }
                                onCancelled: { view.adding = false; plus.forceActiveFocus() }
                                onEditingChanged: if (!editing) view.adding = false
                            }
                        }

                        Dropdown {
                            Layout.alignment: Qt.AlignTop
                            Layout.preferredWidth: 250
                            listWidth: 300
                            items: AudioState.sources.map(n => ({ id: n.name, text: AudioState.deviceLabel(n), icon: Icons.mic }))
                            current: AudioState.defaultSource ? AudioState.defaultSource.name : undefined
                            label: AudioState.defaultSource ? AudioState.deviceLabel(AudioState.defaultSource) : "none"
                            onPicked: id => { const n = AudioState.sources.find(x => x.name === id); if (n) AudioState.setDefaultSource(n) }
                            // gets greener the louder the microphone is
                            leading: Rectangle {
                                id: dot
                                property real level: Math.max(0, Math.min(1, (AudioState.micLevel - 0.3) / 0.45))
                                Behavior on level { NumberAnimation { duration: Theme.hoverMs } }
                                width: 10
                                height: 10
                                radius: 5
                                color: Qt.tint(Theme.border, Qt.rgba(Theme.live.r, Theme.live.g, Theme.live.b, level))
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: 10 + 10 * dot.level
                                    height: width
                                    radius: width / 2
                                    color: Theme.live
                                    opacity: 0.3 * dot.level
                                }
                            }
                        }
                    }

                    // ---- the shown output
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: card.implicitHeight + 2 * Theme.l
                        color: Theme.bgAlt

                        PwNodePeakMonitor { id: outMon; node: view.sink; enabled: AudioState.panelOpen }

                        ColumnLayout {
                            id: card
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.l }
                            spacing: 0

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.m
                                Btn {
                                    square: true
                                    icon: Icons.volume(view.volume, view.muted)
                                    lit: view.muted
                                    onClicked: view.toggleMute()
                                }
                                VolumeSlider {
                                    id: head
                                    Layout.fillWidth: true
                                    value: view.volume
                                    muted: view.muted
                                    peak: outMon.peak || 0
                                    onMoved: v => view.setVolume(v)
                                    onMuteToggled: view.toggleMute()
                                    Keys.onPressed: e => {
                                        if (e.key === Qt.Key_Down && e.modifiers === Qt.NoModifier && list.count > 0) { view.focusRow(0, 2); e.accepted = true }
                                    }
                                }
                                NumberField {
                                    Layout.preferredWidth: 74
                                    suffix: "%"
                                    to: Math.round(Theme.volumeMax * 100)
                                    value: view.volume * 100
                                    onCommitted: v => view.setVolume(v / 100)
                                }

                                // where it plays: a sound device (System output), or a device on the network
                                Dropdown {
                                    id: device
                                    Layout.preferredWidth: 250
                                    listWidth: 340

                                    readonly property var casts: {
                                        const list = []
                                        for (const g of CastState.groups)
                                            // AirPlay devices that are not paired yet are paired in the cast panel
                                            for (const d of g.devs) if (d.kind !== "airplay" || d.paired) list.push(d)
                                        return list
                                    }
                                    items: {
                                        const list = []
                                        if (view.system) {
                                            for (const n of AudioState.sinks) list.push({ id: "sink:" + n.name, text: AudioState.deviceLabel(n), icon: win.deviceIcon(n), group: "Sound devices" })
                                            for (const p of AudioState.profiles) list.push({ id: "profile:" + p.card + "|" + p.profile, text: p.label, group: "Sound card format", ticked: p.active })
                                        } else list.push({ id: "local", text: "This computer", icon: Icons.speaker, group: "Play on" })
                                        const names = { chromecast: "Chromecast", airplay: "AirPlay", dlna: "DLNA" }
                                        for (const d of casts) {
                                            const key = d.kind + d.addr
                                            const elsewhere = !view.casting && CastState.casting && CastState.castKey === key && CastState.castSource.startsWith("audio:")
                                            list.push({ id: "cast:" + key, text: d.name, icon: d.video ? Icons.tv : Icons.speaker, group: "Cast to",
                                                detail: names[d.kind] + (elsewhere ? " · move here" : "") })
                                        }
                                        if (casts.length === 0) list.push({ id: "none", text: CastState.scanning ? "looking for devices…" : "no devices found", group: "Cast to", enabled: false })
                                        return list
                                    }
                                    current: view.casting ? "cast:" + CastState.castKey
                                        : !view.system ? "local" : AudioState.defaultSink ? "sink:" + AudioState.defaultSink.name : undefined
                                    label: view.casting ? CastState.castName
                                        : !view.system ? "This computer" : AudioState.defaultSink ? AudioState.deviceLabel(AudioState.defaultSink) : "nothing"
                                    icon: view.casting ? Icons.cast : view.system ? win.deviceIcon(AudioState.defaultSink) : Icons.speaker
                                    iconColor: !view.casting ? Theme.text : view.connecting ? Theme.change : Theme.live
                                    lineColor: !view.casting ? "transparent" : view.connecting ? Theme.change : Theme.live
                                    onPicked: id => {
                                        if (id === "local") { if (view.casting) CastState.stop() }
                                        else if (id.startsWith("sink:")) {
                                            const n = AudioState.sinks.find(x => "sink:" + x.name === id)
                                            if (view.casting) CastState.stop()
                                            if (n) AudioState.setDefaultSink(n)
                                        } else if (id.startsWith("profile:")) {
                                            const p = AudioState.profiles.find(x => "profile:" + x.card + "|" + x.profile === id)
                                            if (p) AudioState.setProfile(p)
                                        } else {
                                            const d = casts.find(x => "cast:" + x.kind + x.addr === id)
                                            if (!d || (view.casting && CastState.castKey === d.kind + d.addr)) return
                                            CastState.mode = "audio"
                                            CastState.source = view.src
                                            CastState.start(d)
                                        }
                                    }
                                }

                                DangerButton {
                                    visible: !view.system
                                    onConfirmed: {
                                        if (view.casting) CastState.stop()
                                        AudioState.removeOutput(view.cur)
                                        Qt.callLater(view.focusTab)
                                    }
                                }
                            }

                            RowLayout {
                                visible: view.casting
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.m
                                spacing: Theme.xl
                                Item { Layout.fillWidth: true }
                                Switch { text: "Track on the TV"; checked: CastState.metadata; onToggled: CastState.metadata = !CastState.metadata }
                                Switch { text: "Spectrogram"; checked: CastState.spectro; onToggled: CastState.spectro = !CastState.spectro }
                                Btn { text: "Stop casting"; icon: Icons.stop; iconFilled: true; onClicked: { CastState.stop(); device.forceActiveFocus() } }
                            }
                            Label {
                                visible: CastState.status !== "" && !CastState.casting
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.s
                                text: CastState.status
                                color: Theme.bad
                                wrapMode: Text.Wrap
                                elide: Text.ElideNone
                            }

                            Item {
                                id: list
                                readonly property int count: rows.count
                                function itemAt(i) { return rows.itemAt(i) }
                                Layout.fillWidth: true
                                Layout.topMargin: count > 0 ? Theme.l : 0
                                // preferred, not implicit: a layout ignores an implicit height of 0
                                Layout.preferredHeight: Math.max(0, count * view.pitch - Theme.s)
                                Repeater {
                                    id: rows
                                    model: chanIds
                                    delegate: Chan {}
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                Layout.topMargin: Theme.m
                                spacing: Theme.m

                                Dropdown {
                                    id: add
                                    label: "Add channel"
                                    listWidth: 320
                                    items: AudioState.addOptions(view.cur).filter(o => o.heading === undefined).map(o => ({
                                        id: o.kind + ":" + o.key, text: o.label, kind: o.kind, key: o.key,
                                        icon: o.kind === "mic" ? Icons.mic : o.kind === "out" ? Icons.mix : Icons.note,
                                        group: o.kind === "app" ? "Apps" : o.kind === "mic" ? "Microphones" : "Outputs" }))
                                    onPicked: (id, item) => AudioState.addChannel(view.cur, item.kind, item.key)
                                }
                                Item { Layout.fillWidth: true }
                                TextField {
                                    visible: !view.system
                                    Layout.preferredWidth: 180
                                    prefix: "name"
                                    maxLength: 32
                                    value: view.out ? view.out.name : ""
                                    valid: text.trim() !== ""
                                    onCommitted: t => AudioState.renameOutput(view.cur, t)
                                }
                                // the programs that record from this output's microphone
                                Dropdown {
                                    visible: !view.system
                                    label: "More options"
                                    listWidth: 300
                                    keepOpen: true
                                    readonly property var users: view.system ? [] : AudioState.micUsers(view.cur).map(n => n.id)
                                    items: view.system ? [] : AudioState.captures.map(n => ({ id: n.id, text: AudioState.appName(n), icon: Icons.mic,
                                        group: "Use as microphone in", ticked: users.includes(n.id) }))
                                    onPicked: id => {
                                        const n = AudioState.captures.find(x => x.id === id)
                                        if (n) AudioState.route(n, users.includes(id) ? null : AudioState.byName["hypr_out_" + view.cur + "_mic"])
                                    }
                                }
                                NumberField {
                                    prefix: "new channels lower"
                                    suffix: "%"
                                    zeroDim: true
                                    value: AudioState.cfg.duckDefault === undefined ? 50 : AudioState.cfg.duckDefault
                                    onCommitted: v => AudioState.setDuckDefault(v)
                                }
                                Switch {
                                    text: "Ducking"
                                    checked: view.out !== null && view.out.ducking
                                    onToggled: AudioState.setOutput(view.cur, { ducking: !view.out.ducking })
                                }
                            }
                        }
                    }
                }
            }

            // a removed channel can be taken back for a moment
            Item {
                id: toast
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: AudioState.removed ? box.height + Theme.m : 0
                Rectangle {
                    id: box
                    visible: AudioState.removed !== null
                    anchors { bottom: parent.bottom; horizontalCenter: parent.horizontalCenter }
                    width: 340
                    height: Theme.control + 2 * Theme.s
                    color: Theme.well
                    border.color: Theme.border
                    border.width: 1
                    Label {
                        anchors { left: parent.left; leftMargin: Theme.l; right: undo.left; rightMargin: Theme.m; verticalCenter: parent.verticalCenter }
                        text: AudioState.removed ? AudioState.removed.label + " removed" : ""
                    }
                    Btn {
                        id: undo
                        anchors { right: parent.right; rightMargin: Theme.s; verticalCenter: parent.verticalCenter }
                        text: "Undo"
                        onClicked: AudioState.restoreRemoved()
                    }
                }
            }
        }
    }
}
