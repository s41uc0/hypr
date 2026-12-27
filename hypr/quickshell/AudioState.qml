pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Services.Mpris
import QtQuick
import QtQml

// Audio for the bar and AudioPanel.qml.
//
// The model: the System output (always there: everything that plays, on the device you pick) and virtual
// outputs you add. A virtual output is a speaker and a microphone with the same name, so apps can play to it
// or record from it. Every output has channels (an app, a microphone, or another output), each with its own
// volume. The channel order is the priority: a channel can lower itself while any channel above it plays (ducking).
//
// Under the hood: a virtual output is one pw-loopback (virtual sink + source), a channel is one pw-loopback into
// it (apps are copied in with pw-link, so they keep playing on the system output too), and the ducking runs here.
// Settings are kept in the quickshell state dir (audio.json).
Scope {
    id: root
    property bool panelOpen: false
    property string tab: "system"      // the output the panel shows (remembered)
    onTabChanged: saveSoon.restart()
    onPanelOpenChanged: {
        if (panelOpen) refresh()
        else speaking = false
    }

    // ---- settings ----------------------------------------------------------------------------------------
    // channel: { id, kind: "app" | "mic" | "out", key, volume, muted, duck }
    //   key: app name | microphone node name | "system" or an output id; duck: dB lowered while a channel above plays
    property var cfg: ({
        next: 1,
        duckUnit: "pct",
        duckDefault: 50,        // % a new channel is lowered by while a channel above it plays (100 is silent)
        system: { id: "system", name: "System output", ducking: true, channels: [] },
        outputs: []
    })

    function outById(id) {
        if (id === "system") return cfg.system
        for (const o of cfg.outputs) if (o.id === id) return o
        return null
    }
    function mutate(fn) {
        const c = JSON.parse(JSON.stringify(cfg))
        fn(c)
        cfg = c
        rebuild()
        saveSoon.restart()
    }
    function pick(c, id) { return id === "system" ? c.system : c.outputs.find(o => o.id === id) }

    function addOutput(name) {
        const n = name.trim()
        if (n === "") return
        mutate(c => c.outputs.push({ id: "o" + c.next++, name: n, ducking: true, volume: 1, muted: false, channels: [] }))
    }
    function renameOutput(id, name) {
        const n = name.trim()
        if (n !== "") mutate(c => { pick(c, id).name = n })
    }
    function removeOutput(id) {
        mutate(c => {
            c.outputs = c.outputs.filter(o => o.id !== id)
            for (const o of [c.system].concat(c.outputs)) o.channels = o.channels.filter(ch => !(ch.kind === "out" && ch.key === id))
        })
    }
    function setOutput(id, patch) { mutate(c => Object.assign(pick(c, id), patch)) }

    // does output `inner` (directly or through others) feed output `outer`?
    function feeds(inner, outer) {
        const o = outById(outer)
        if (!o) return false
        for (const ch of o.channels) {
            if (ch.kind !== "out") continue
            if (ch.key === inner || feeds(inner, ch.key)) return true
        }
        return false
    }

    function addChannel(oid, kind, key) {
        mutate(c => {
            const o = pick(c, oid)
            const old = o.channels.find(ch => ch.kind === kind && ch.key === key)
            if (old) {
                // a program removed from the system output comes back at the bottom
                if (old.hidden) { o.channels.splice(o.channels.indexOf(old), 1); delete old.hidden; o.channels.push(old) }
                return
            }
            o.channels.push({ id: c.next++, kind: kind, key: key, volume: 1, muted: false, duck: c.duckDefault === undefined ? 50 : c.duckDefault })
        })
    }
    function setDuckDefault(pct) { mutate(c => { c.duckDefault = Math.max(0, Math.min(100, pct)) }) }
    // a program removed from the system output is only hidden there, or it would join again the next time it plays
    property var removed: null          // { oid, index, ch, label }: the last one removed, offered back for 6 s
    Timer { id: forget; interval: 6000; onTriggered: root.removed = null }
    function removeChannel(oid, cid) {
        const out = outById(oid)
        const index = out ? out.channels.findIndex(x => x.id === cid) : -1
        if (index < 0) return
        const was = out.channels[index]
        removed = { oid: oid, index: index, ch: Object.assign({}, was), label: chLabel(was) }
        forget.restart()
        mutate(c => {
            const o = pick(c, oid)
            const ch = o.channels.find(x => x.id === cid)
            if (ch && oid === "system" && ch.kind === "app") ch.hidden = true
            else o.channels = o.channels.filter(x => x.id !== cid)
        })
    }
    // put it back where it was, with its settings
    function restoreRemoved() {
        const r = removed
        removed = null
        // an output that was a channel may be gone by now, or feed this one in the meantime
        if (!r || !outById(r.oid) || (r.ch.kind === "out" && r.ch.key !== "system" && (!outById(r.ch.key) || feeds(r.oid, r.ch.key)))) return
        mutate(c => {
            const o = pick(c, r.oid)
            const old = o.channels.find(x => x.kind === r.ch.kind && x.key === r.ch.key)
            if (old) delete old.hidden
            else o.channels.splice(r.index, 0, r.ch)
        })
    }
    function setChannel(oid, cid, patch) {
        mutate(c => { const ch = pick(c, oid).channels.find(x => x.id === cid); if (ch) Object.assign(ch, patch) })
    }
    // move a channel up or down in the order it is shown
    function moveChannel(oid, cid, delta) {
        mutate(c => {
            const o = pick(c, oid)
            const vis = visible(o)
            const i = vis.findIndex(ch => ch.id === cid)
            const j = Math.max(0, Math.min(vis.length - 1, i + delta))
            if (i < 0 || i === j) return
            const target = vis[j].id
            const item = o.channels.splice(o.channels.findIndex(ch => ch.id === cid), 1)[0]
            const at = o.channels.findIndex(ch => ch.id === target)
            o.channels.splice(delta > 0 ? at + 1 : at, 0, item)
        })
    }

    FileView {
        id: store
        path: Quickshell.statePath("audio.json")
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (d.v === 2) {
                    const c = d.cfg
                    // older settings counted ducking in dB: turn them into percentages of the volume
                    if (c.duckUnit !== "pct") {
                        const pct = db => Math.round(100 * (1 - Math.pow(10, -db / 60)))
                        for (const o of [c.system].concat(c.outputs)) for (const ch of o.channels) if (ch.duck > 0) ch.duck = pct(ch.duck)
                        c.duckDefault = pct(c.duckDefault === undefined ? 50 : c.duckDefault)
                        c.duckUnit = "pct"
                    }
                    if (typeof d.tab === "string") root.tab = d.tab
                    root.cfg = c; root.rebuild(); root.listKey = ""; root.refresh()
                    // what a cast hid and muted: it goes on through a restart of the shell (castCheck undoes it when not)
                    root.castHidden = d.castHidden || []; root.castMuted = d.castMuted || []
                    root.castPrev = d.castPrev || ""
                }
            } catch (e) {}
        }
    }
    Timer { id: saveSoon; interval: 400; onTriggered: store.setText(JSON.stringify({ v: 2, tab: root.tab, cfg: root.cfg, castHidden: root.castHidden, castMuted: root.castMuted, castPrev: root.castPrev })) }

    // ---- what PipeWire has -------------------------------------------------------------------------------
    property var byName: ({})       // every node by node.name
    property var sinks: []          // real output devices
    property var sources: []        // real microphones
    property var playbacks: []      // programs playing
    property var captures: []       // programs recording
    property string listKey: ""

    readonly property var defaultSink: Pipewire.defaultAudioSink
    readonly property var defaultSource: Pipewire.defaultAudioSource

    function prop(n, k) {
        const v = n.properties[k]
        return v === undefined ? "" : String(v)
    }
    function deviceLabel(n) { return n.description || n.nickname || n.name }
    function appName(n) { return prop(n, "application.name") || n.description || n.name }
    function percent(v) { return Math.round(v * 100) + "%" }
    // 0..1 position of a peak as pipewire reports it (cube root of the amplitude) on a -60..0 dB meter
    function meterPos(peak) { return Math.max(0, Math.min(1, (60 * Math.log(Math.max(peak, 1e-6)) / Math.LN10 + 60) / 60)) }

    function internal(n) {
        return /hypr[-_](out|ch|discard)|wavectl-meter/.test(n.name)
            || prop(n, "node.passive") === "true"
            || /quickshell/i.test(prop(n, "application.name") + prop(n, "application.process.binary"))
    }
    // The media player (MPRIS) of a program, if it has one: matched by desktop entry or name; the one playing wins.
    function playerFor(name) {
        const k = name.toLowerCase()
        let found = null
        for (const p of Mpris.players.values) {
            const de = (p.desktopEntry || "").toLowerCase()
            const id = (p.identity || "").toLowerCase()
            const match = (de !== "" && (de === k || k.includes(de) || de.includes(k))) || (id !== "" && (id.includes(k) || k.includes(id)))
            if (!match) continue
            if (p.isPlaying) return p
            if (!found) found = p
        }
        return found
    }
    function appRunning(name) { return playbacks.some(n => appName(n) === name) }
    // the channels of an output as they are listed: the system output shows only the programs that are running
    function visible(o) { return o.channels.filter(ch => !ch.hidden && (o.id !== "system" || ch.kind !== "app" || appRunning(ch.key))) }

    function refresh() {
        const all = Pipewire.nodes.values
        const sk = [], sr = [], pb = [], cp = [], map = {}
        for (const n of all) {
            map[n.name] = n
            const k = prop(n, "media.class")
            if (k === "Audio/Sink") { if (!n.name.startsWith("hypr_")) sk.push(n) }
            else if (k === "Audio/Source" || k === "Audio/Source/Virtual") { if (!n.name.startsWith("hypr_")) sr.push(n) }
            else if (k === "Stream/Output/Audio") { if (!internal(n)) pb.push(n) }
            else if (k === "Stream/Input/Audio") { if (!internal(n)) cp.push(n) }
        }
        const byDevice = (a, b) => deviceLabel(a).localeCompare(deviceLabel(b))
        const byApp = (a, b) => appName(a).localeCompare(appName(b)) || a.id - b.id
        sk.sort(byDevice); sr.sort(byDevice); pb.sort(byApp); cp.sort(byApp)

        const key = all.map(n => n.id + n.name).join(",") + "|" + [sk, sr, pb, cp].map(l => l.map(n => n.id + deviceLabel(n) + appName(n)).join(",")).join("|")
        if (key === listKey) return
        listKey = key
        byName = map
        sinks = sk; sources = sr; playbacks = pb; captures = cp

        // programs that start playing join the system output on their own
        const known = cfg.system.channels.filter(ch => ch.kind === "app").map(ch => ch.key)
        const fresh = pb.map(appName).filter((a, i, l) => l.indexOf(a) === i && !known.includes(a))
        if (fresh.length > 0)
            mutate(c => { for (const a of fresh) c.system.channels.push({ id: c.next++, kind: "app", key: a, volume: 1, muted: false, duck: c.duckDefault === undefined ? 50 : c.duckDefault }) })
        else
            rebuild()
        if (anyApp) linkSoon.restart()
    }

    // A program removed from the system output stops playing on the speakers: it is moved to a silent
    // "discard" output. Copies of it in other outputs keep working (they are taken from the program itself).
    property bool anyHidden: false
    property var routedAway: ({})       // stream id -> id of the discard sink it was sent to
    property var routedAt: ({})         // stream id -> when
    function syncHidden() {
        const hidden = cfg.system.channels.filter(ch => ch.kind === "app" && ch.hidden).map(ch => ch.key)
        anyHidden = hidden.length > 0 || windowApps.length > 0
        const discard = byName["hypr_discard"]
        const now = Date.now()
        for (const n of playbacks) {
            const cast = windowApps.includes(appName(n))
            const sink = cast ? byName["hypr_cast_win"] : discard
            const away = cast || hidden.includes(appName(n))
            if (away && sink) {
                // send it again when the discard sink was recreated, or when it is playing somewhere else anyway
                const peer = peerOf(n, true)
                const elsewhere = peer !== null && peer.id !== sink.id && now - (routedAt[n.id] || 0) > 2000
                if (routedAway[n.id] !== sink.id || elsewhere) { route(n, sink); routedAway[n.id] = sink.id; routedAt[n.id] = now }
            } else if (!away && routedAway[n.id] !== undefined) { route(n, null); delete routedAway[n.id] }
        }
    }
    Timer { interval: 2000; running: root.anyHidden; repeat: true; onTriggered: root.syncHidden() }
    Process {
        running: root.anyHidden
        command: ["setpriv", "--pdeathsig", "TERM", "pw-loopback", "-n", "hypr-discard",
            "-i", "media.class=Audio/Sink node.name=hypr_discard node.description=\"Discard\"",
            "-o", "node.passive=true node.autoconnect=false"]
    }

    // Casting an output: the programs in it stop playing on the speakers while it is cast (they are hidden on the
    // system output, like the "remove" of a channel there) and come back when the cast ends. See CastState.
    property var castHidden: []         // keys of the system channels hidden for the cast
    property var castMuted: []          // [{ oid, id }] channels in other outputs muted for the cast
    function castMute(oid, on) {
        if (on) {
            const o = outById(oid)
            if (!o || oid === "system") return
            const keys = o.channels.filter(ch => ch.kind === "app").map(ch => ch.key)
            const todo = cfg.system.channels.filter(ch => ch.kind === "app" && !ch.hidden && keys.includes(ch.key)).map(ch => ch.key)
            // the same programs in other outputs, and this output used as a channel elsewhere: muted there too
            const mute = []
            for (const other of [cfg.system].concat(cfg.outputs)) {
                if (other.id === oid) continue
                for (const ch of other.channels) {
                    if (ch.muted) continue
                    if ((ch.kind === "app" && keys.includes(ch.key) && other.id !== "system") || (ch.kind === "out" && ch.key === oid)) mute.push({ oid: other.id, id: ch.id })
                }
            }
            if (todo.length === 0 && mute.length === 0) return
            castHidden = todo; castMuted = mute
            mutate(c => {
                for (const ch of c.system.channels) if (todo.includes(ch.key) && ch.kind === "app") ch.hidden = true
                for (const m of mute) { const ch = pick(c, m.oid).channels.find(x => x.id === m.id); if (ch) ch.muted = true }
            })
        } else if (castHidden.length > 0 || castMuted.length > 0) {
            const back = castHidden, unmute = castMuted
            castHidden = []; castMuted = []
            mutate(c => castUndo(c, back, unmute))
        }
    }
    // Casting a window: its programs play into the cast's silent output instead (syncHidden), and the copies of
    // them in other outputs are muted, so they are heard on the TV and no longer here.
    property var windowApps: []
    function castApps(apps) {
        if (apps.length === 0 && windowApps.length === 0) return
        windowApps = apps
        const mute = []
        for (const o of cfg.outputs) for (const ch of o.channels) if (ch.kind === "app" && !ch.muted && apps.includes(ch.key)) mute.push({ oid: o.id, id: ch.id })
        if (apps.length === 0) {
            const unmute = castMuted
            castMuted = []
            if (unmute.length > 0) mutate(c => castUndo(c, [], unmute))
        } else if (mute.length > 0) {
            castMuted = castMuted.concat(mute)
            mutate(c => { for (const m of mute) { const ch = pick(c, m.oid).channels.find(x => x.id === m.id); if (ch) ch.muted = true } })
        }
        syncHidden()
    }
    function castUndo(c, back, unmute) {
        for (const ch of c.system.channels) if (back.includes(ch.key) && ch.kind === "app") ch.hidden = false
        for (const m of unmute) { const o = pick(c, m.oid); const ch = o ? o.channels.find(x => x.id === m.id) : null; if (ch) ch.muted = false }
    }
    // the undo list is saved with the settings (audio.json): a restart of the shell in the middle of a cast
    // would otherwise leave those programs hidden or muted for good
    onCastHiddenChanged: saveSoon.restart()
    onCastMutedChanged: saveSoon.restart()

    // Casting a screen: all sound is redirected to a silent "cast" output that is recorded and sent along, so it plays
    // on the TV and no longer here. The default output is put back when the cast ends. See CastState.
    property bool castRedirect: false
    property string castPrev: ""        // node name of the default output before the cast
    Kept {
        name: "hypr-cast"
        want: root.castRedirect
        cmd: ["pw-loopback", "-n", "hypr-cast",
            "-i", "media.class=Audio/Sink node.name=hypr_cast node.description=\"Cast\"",
            "-o", "node.passive=true node.autoconnect=false"]
    }
    Timer {
        interval: 250; running: root.castRedirect; repeat: true
        onTriggered: {
            const n = root.byName["hypr_cast"]
            if (n && root.defaultSink !== n) {
                if (root.castPrev === "" && root.defaultSink) root.castPrev = root.defaultSink.name
                Pipewire.preferredDefaultAudioSink = n
            }
        }
    }
    function restoreSink() {
        const n = byName[castPrev]
        if (n) Pipewire.preferredDefaultAudioSink = n
        castPrev = ""
    }
    onCastRedirectChanged: if (!castRedirect && castPrev !== "") restoreSink()
    onCastPrevChanged: saveSoon.restart()
    // a cast that ended while the shell was away: undo what it left behind
    Timer {
        id: castCheck
        interval: 3000; running: true
        onTriggered: {
            if (CastState.casting) return
            Quickshell.execDetached(["hyprctl", "output", "remove", "cast-window"])   // no-op when it is not there
            root.castMute("", false)
            if (root.castPrev !== "") root.restoreSink()
            Quickshell.execDetached(["python3", Quickshell.shellPath("keep.py"), "stop", "hypr-cast"])
        }
    }

    // a node only shows its properties (and volume) once it is bound, so bind all of them
    PwObjectTracker { objects: (Pipewire.ready && Pipewire.nodes.values) || [] }
    Connections { target: Pipewire.nodes; function onValuesChanged() { root.refresh() } }
    Connections { target: Pipewire; function onReadyChanged() { root.refresh() } }
    Connections { target: Pipewire; function onDefaultAudioSinkChanged() { root.rebuild() } }
    // node properties do not notify, so look again every second, also with the panel closed: a program that starts
    // playing shows up before its properties are loaded, and ducking needs to know it (refresh does nothing when nothing changed)
    Timer { interval: 1000; running: true; repeat: true; onTriggered: root.refresh() }
    Component.onCompleted: refresh()

    // Card profiles with an output (Bluetooth headphones: high quality A2DP, headset HFP/mSBC...): only the
    // active profile has a sink, so the other formats are listed here and switched with pactl.
    property var profiles: []       // { card, profile, label, active }
    Process {
        id: cardList
        command: ["pactl", "-f", "json", "list", "cards"]
        stdout: StdioCollector { onStreamFinished: root.readCards(text) }
    }
    Process { id: cardSet }
    Timer { interval: 3000; running: root.panelOpen; repeat: true; triggeredOnStart: true; onTriggered: if (!cardList.running) cardList.running = true }
    function readCards(text) {
        let cards
        try { cards = JSON.parse(text) } catch (e) { return }
        const out = []
        for (const c of cards) {
            const ps = Object.keys(c.profiles || {}).filter(k => k !== "off" && (c.profiles[k].sinks || 0) > 0 && c.profiles[k].available !== false)
            if (ps.length < 2) continue
            const dev = (c.properties && c.properties["device.description"]) || c.name
            for (const k of ps) out.push({ card: c.name, profile: k, label: dev + "  ·  " + c.profiles[k].description, active: c.active_profile === k })
        }
        if (JSON.stringify(out) !== JSON.stringify(profiles)) profiles = out
    }
    function setProfile(p) {
        cardSet.command = ["pactl", "set-card-profile", p.card, p.profile]
        cardSet.running = true
    }

    function hasNode(name) { return byName[name] !== undefined }
    function setDefaultSink(n) { Pipewire.preferredDefaultAudioSink = n }
    function setDefaultSource(n) { Pipewire.preferredDefaultAudioSource = n }

    // The device a stream is linked to right now (its output for a playback, its input for a recording), or null.
    function peerOf(stream, playback) {
        for (const g of Pipewire.linkGroups.values) {
            const other = playback ? (g.source.id === stream.id ? g.target : null) : (g.target.id === stream.id ? g.source : null)
            if (other && !prop(other, "media.class").startsWith("Stream/")) return other
        }
        return null
    }
    // Move a stream to a device (null: back to the default), the way pavucontrol does it: the target in the default metadata.
    function route(stream, device) {
        const id = String(stream.id)
        if (device) {
            const serial = prop(device, "object.serial")
            // a node that was just created may not show its serial yet: the name does as well
            if (serial !== "") Quickshell.execDetached(["pw-metadata", "-n", "default", id, "target.object", serial, "Spa:Id"])
            else Quickshell.execDetached(["pw-metadata", "-n", "default", id, "target.object", device.name, "Spa:String"])
            Quickshell.execDetached(["pw-metadata", "-n", "default", id, "target.node", String(device.id), "Spa:Id"])
        } else {
            Quickshell.execDetached(["pw-metadata", "-n", "default", "-d", id, "target.object"])
            Quickshell.execDetached(["pw-metadata", "-n", "default", "-d", id, "target.node"])
        }
    }
    // programs that record from this output's microphone
    function micUsers(oid) {
        const mic = byName["hypr_out_" + oid + "_mic"]
        if (!mic) return []
        return captures.filter(n => { const p = peerOf(n, false); return p !== null && p.id === mic.id })
    }

    // ---- what the panel lists ----------------------------------------------------------------------------
    // Kept as plain ids so the panel's rows are not rebuilt (and a drag interrupted) on every volume change.
    property var outIds: ["system"]
    property var rows: ({ system: [] })
    property string layoutKey: ""
    function relayout() {
        const ids = ["system"].concat(cfg.outputs.map(o => o.id))
        const map = {}
        for (const id of ids) map[id] = visible(outById(id)).map(ch => ch.id)
        const key = JSON.stringify([ids, map])
        if (key === layoutKey) return
        layoutKey = key
        outIds = ids
        rows = map
    }
    function channelById(oid, cid) {
        const o = outById(oid)
        if (!o) return null
        return o.channels.find(ch => ch.id === cid) || null
    }

    function chNodes(oid, ch) {
        if (ch.kind === "app") return playbacks.filter(n => appName(n) === ch.key)
        let n = null
        if (ch.kind === "mic") n = byName[ch.key]
        else n = ch.key === "system" ? defaultSink : byName["hypr_out_" + ch.key]
        return n ? [n] : []
    }
    function chLabel(ch) {
        if (ch.kind === "app") return ch.key
        if (ch.kind === "mic") { const n = byName[ch.key]; return n ? deviceLabel(n) : ch.key }
        if (ch.key === "system") return "System output"
        const o = outById(ch.key)
        return o ? o.name : "removed output"
    }
    readonly property var palette: ["#d08770", "#a3be8c", "#b48ead", "#ebcb8b", "#88c0d0", "#bf616a", "#81a1c1"]
    function appColor(name) {
        let h = 0
        for (let i = 0; i < name.length; i++) h = (h * 31 + name.charCodeAt(i)) >>> 0
        return palette[h % palette.length]
    }

    // what "+ add channel" offers for an output
    function addOptions(oid) {
        const o = outById(oid)
        if (!o) return []
        const has = (kind, key) => o.channels.some(ch => !ch.hidden && ch.kind === kind && ch.key === key)
        const list = []
        const section = (title, items) => { if (items.length > 0) list.push({ heading: title }); for (const i of items) list.push(i) }
        section("APPS", playbacks.map(appName).filter((a, i, l) => l.indexOf(a) === i && !has("app", a))
            .map(a => ({ oid: oid, kind: "app", key: a, label: a })))
        section("MICROPHONES", sources.filter(n => !has("mic", n.name)).map(n => ({ oid: oid, kind: "mic", key: n.name, label: deviceLabel(n) })))
        const outs = []
        if (oid !== "system" && !has("out", "system")) outs.push({ oid: oid, kind: "out", key: "system", label: "System output" })
        for (const x of cfg.outputs) {
            if (x.id === oid || has("out", x.id) || feeds(oid, x.id)) continue
            outs.push({ oid: oid, kind: "out", key: x.id, label: x.name })
        }
        section("OUTPUTS", outs)
        return list
    }

    // ---- volumes and ducking -----------------------------------------------------------------------------
    property var states: ({})       // per channel: { gain (dB), user (linear), dirty, act, since, t }
    property var levels: ({})       // node id -> { v: peak, t: when }
    property int stateRev: 0        // bumped when something the panel shows changes
    property bool anyDuck: false

    function chState(id) {
        return states[id] || (states[id] = { gain: 0, user: undefined, dirty: false, act: 0, since: 0, t: Date.now() })
    }
    function isSystemApp(oid, ch) { return oid === "system" && ch.kind === "app" }

    // the volume the slider shows (for a program on the system output: the program's own volume, not the ducked one)
    function volumeOf(oid, ch) {
        stateRev
        if (isSystemApp(oid, ch)) {
            const st = chState(ch.id)
            if (st.dirty && st.user !== undefined) return st.user
            const ns = chNodes(oid, ch)
            return ns.length > 0 && ns[0].audio ? ns[0].audio.volume : 1
        }
        return ch.volume
    }
    function mutedOf(oid, ch) {
        if (isSystemApp(oid, ch)) {
            const ns = chNodes(oid, ch)
            return ns.length > 0 && ns[0].audio ? ns[0].audio.muted : false
        }
        return ch.muted
    }
    function gainOf(ch) { stateRev; return chState(ch.id).gain }

    function setVolume(oid, ch, v) {
        if (isSystemApp(oid, ch)) {
            const st = chState(ch.id)
            const lin = 1 - st.gain / 100
            if (st.dirty) st.user = v
            for (const n of chNodes(oid, ch)) if (n.audio) n.audio.volume = v * lin
            stateRev++
        } else setChannel(oid, ch.id, { volume: v })
    }
    function toggleMute(oid, ch) {
        if (isSystemApp(oid, ch)) {
            for (const n of chNodes(oid, ch)) if (n.audio) n.audio.muted = !n.audio.muted
            stateRev++
        } else setChannel(oid, ch.id, { muted: !ch.muted })
    }

    // settings changed from inside the tick are applied a moment later, not while it is looping over them
    property var pending: []
    function queue(oid, cid, patch) { pending.push([oid, cid, patch]); flushSoon.restart() }
    Timer {
        id: flushSoon
        interval: 60
        onTriggered: {
            const list = root.pending
            root.pending = []
            root.mutate(c => {
                for (const [oid, cid, patch] of list) {
                    const o = root.pick(c, oid)
                    const ch = o ? o.channels.find(x => x.id === cid) : null
                    if (!ch) continue
                    if (patch.user === null) delete ch.user
                    else Object.assign(ch, patch)
                }
            })
        }
    }

    function tick() {
        const now = Date.now()
        let changed = false
        for (const o of [cfg.system].concat(cfg.outputs)) {
            if (o.id !== "system") {
                const sink = byName["hypr_out_" + o.id]
                if (sink && sink.audio) {
                    const want = o.muted ? 0 : o.volume
                    if (Math.abs(sink.audio.volume - want) > 0.003) sink.audio.volume = want
                }
            }
            let higher = false
            const vis = visible(o)
            // A program that is no longer listed (removed, or stopped) must not keep the lowered volume it had.
            if (o.id === "system") for (const ch of o.channels) {
                if (ch.kind !== "app" || vis.includes(ch)) continue
                const st = chState(ch.id)
                const nodes = chNodes(o.id, ch)
                if (nodes.length > 0 && (st.dirty || st.gain !== 0 || (ch.user !== undefined && ch.user !== null))) {
                    const v = st.user !== undefined ? st.user : (ch.user ? ch.user : 1)
                    for (const n of nodes) if (n.audio) n.audio.volume = v
                    st.dirty = false; st.gain = 0; st.act = 0; st.user = undefined
                    queue(o.id, ch.id, { user: null })
                }
            }
            for (const ch of vis) {
                const st = chState(ch.id)
                const dt = Math.min(200, now - st.t)
                st.t = now

                // duck: down fast, back up slowly
                // g is how many percent the volume is lowered right now
                const target = o.ducking && ch.duck > 0 && higher ? ch.duck : 0
                const rate = Math.max(ch.duck, st.gain, 10)
                let g = st.gain
                if (g < target) g = Math.min(target, g + rate / 60 * dt)
                else if (g > target) g = Math.max(target, g - rate / 800 * dt)
                if (Math.abs(g - st.gain) > 0.01) changed = true
                st.gain = g
                const lin = 1 - g / 100

                const nodes = chNodes(o.id, ch)
                if (isSystemApp(o.id, ch)) {
                    // a volume left lowered by an earlier run (the shell stopped while it was ducked) is put back first
                    if (!st.init && nodes.length > 0) {
                        st.init = true
                        if (ch.user !== undefined && ch.user !== null) {
                            st.user = ch.user
                            for (const n of nodes) if (n.audio) n.audio.volume = ch.user
                            queue(o.id, ch.id, { user: null })
                        }
                    }
                    for (const n of nodes) {
                        if (!n.audio) continue
                        if (g === 0 && !st.dirty) { st.user = n.audio.volume; continue }
                        if (st.user === undefined) st.user = n.audio.volume
                        const want = st.user * lin
                        if (Math.abs(n.audio.volume - want) > 0.003) n.audio.volume = want
                        const was = st.dirty
                        st.dirty = g !== 0
                        // remember the real volume while it is lowered, so it can be restored after a restart
                        if (!was && st.dirty) queue(o.id, ch.id, { user: st.user })
                        else if (was && !st.dirty) queue(o.id, ch.id, { user: null })
                    }
                } else {
                    const out = byName["output.hypr-ch-" + ch.id]
                    if (out && out.audio) {
                        const want = (ch.muted ? 0 : ch.volume) * lin
                        if (Math.abs(out.audio.volume - want) > 0.003) out.audio.volume = want
                    }
                }

                // is it playing: above -50 dB for 40 ms (the monitor reports every 43 ms), and for 1.5 s after it stops
                let peak = 0
                for (const n of nodes) {
                    const l = levels[n.id]
                    if (l && now - l.t < 500) peak = Math.max(peak, l.v)
                }
                let db = peak > 0 ? 20 * Math.log(peak) / Math.LN10 : -120
                // the meter sees the ducked volume: add it back (amplitude is the volume cubed)
                if (isSystemApp(o.id, ch)) db -= 60 * Math.log(Math.max(lin, 0.001)) / Math.LN10
                const above = db > -50
                const before = st.act
                if (st.act === 0) { if (above) { st.act = 1; st.since = now } }
                else if (st.act === 1) { if (!above) st.act = 0; else if (now - st.since >= 40) st.act = 2 }
                else if (st.act === 2) { if (!above) { st.act = 3; st.since = now } }
                else if (st.act === 3) { if (above) st.act = 2; else if (now - st.since >= 1500) st.act = 0 }
                if (before !== st.act) changed = true
                if (st.act >= 2) higher = true
            }
        }
        if (changed) stateRev++
    }
    Timer { interval: root.anyDuck ? 20 : 250; running: true; repeat: true; onTriggered: root.tick() }

    // nodes whose level decides who is playing: everything above a channel that can duck
    property var watchNodes: []
    property string watchKey: ""
    function rebuildWatch() {
        const list = [], seen = {}
        for (const o of [cfg.system].concat(cfg.outputs)) {
            if (!o.ducking) continue
            const vis = visible(o)
            let last = -1
            vis.forEach((ch, i) => { if (ch.duck > 0) last = i })
            for (let i = 0; i < last; i++)
                for (const n of chNodes(o.id, vis[i])) if (!seen[n.id]) { seen[n.id] = true; list.push(n) }
        }
        const key = list.map(n => n.id).join(",")
        if (key !== watchKey) { watchKey = key; watchNodes = list }
    }
    Instantiator {
        model: root.watchNodes
        delegate: PwNodePeakMonitor {
            required property var modelData
            node: modelData
            enabled: true
            onPeakChanged: root.levels[modelData.id] = { v: peak, t: Date.now() }
        }
    }

    // ---- the processes -----------------------------------------------------------------------------------
    // The processes live in two ListModels that are brought up to date entry by entry: only the loopback that was
    // added, removed or changed is started or stopped, the rest keeps running (so nothing playing is cut off).
    ListModel { id: outModel }      // virtual outputs: { oid, name, sig }
    ListModel { id: chanModel }     // channel loopbacks: { cid, kind, from, monitor, to, sig }
    property var appChans: []       // channels that copy a program in: { id, key }
    property bool anyApp: false

    function syncModel(model, idRole, want) {
        const wanted = {}
        for (const w of want) wanted[w[idRole]] = w
        for (let i = model.count - 1; i >= 0; i--) {
            const m = model.get(i)
            const w = wanted[m[idRole]]
            if (!w || w.sig !== m.sig) model.remove(i)
        }
        const have = {}
        for (let i = 0; i < model.count; i++) have[model.get(i)[idRole]] = true
        for (const w of want) if (!have[w[idRole]]) model.append(w)
    }

    function rebuild() {
        const os = cfg.outputs.map(o => ({ oid: o.id, name: o.name, sig: o.name }))
        const sysName = defaultSink ? defaultSink.name : ""
        const cs = [], apps = []
        for (const o of [cfg.system].concat(cfg.outputs)) {
            for (const ch of o.channels) {
                if (o.id === "system" && ch.kind === "app") continue        // programs already play on the system output
                let from = "", monitor = false
                if (ch.kind === "mic") from = ch.key
                else if (ch.kind === "out") { from = ch.key === "system" ? sysName : "hypr_out_" + ch.key; monitor = true }
                else apps.push({ id: ch.id, key: ch.key })
                const to = o.id === "system" ? "" : "hypr_out_" + o.id
                cs.push({ cid: ch.id, kind: ch.kind, from: from, monitor: monitor, to: to, sig: [ch.kind, from, monitor, to].join("|") })
            }
        }
        syncModel(outModel, "oid", os)
        syncModel(chanModel, "cid", cs)
        if (JSON.stringify(apps) !== JSON.stringify(appChans)) { appChans = apps; anyApp = apps.length > 0 }
        anyDuck = cfg.system.ducking && cfg.system.channels.some(ch => ch.duck > 0)
            || cfg.outputs.some(o => o.ducking && o.channels.some(ch => ch.duck > 0))
        relayout()
        rebuildWatch()
        syncHidden()
    }

    function clean(s) { return s.replace(/["\\]/g, "") }

    Instantiator {
        model: outModel
        delegate: Process {
            required property string oid
            required property string name
            running: true
            command: ["setpriv", "--pdeathsig", "TERM", "pw-loopback", "-n", "hypr-out-" + oid,
                "-i", "media.class=Audio/Sink node.name=hypr_out_" + oid + " node.description=\"" + root.clean(name) + "\"",
                "-o", "media.class=Audio/Source node.name=hypr_out_" + oid + "_mic node.description=\"" + root.clean(name) + "\""]
        }
    }
    Instantiator {
        model: chanModel
        delegate: Process {
            required property int cid
            required property string kind
            required property string from
            required property bool monitor
            required property string to
            // only while both ends exist: a missing target would silently fall back to the default device
            running: (kind === "app" || root.hasNode(from)) && (to === "" || root.hasNode(to))
            command: {
                const c = ["setpriv", "--pdeathsig", "TERM", "pw-loopback", "-n", "hypr-ch-" + cid]
                if (kind === "app") c.push("-i", "node.passive=true node.autoconnect=false node.dont-reconnect=true")
                else c.push("-C", from, "-i", "node.passive=true" + (monitor ? " stream.capture.sink=true" : ""))
                if (to !== "") c.push("-P", to)
                c.push("-o", "node.passive=true")
                return c
            }
        }
    }

    // A program is copied into a channel by linking its output ports to the loopback's input ports.
    Process {
        id: dump
        command: ["pw-dump"]
        stdout: StdioCollector { onStreamFinished: root.reconcile(text) }
    }
    Timer { id: linkSoon; interval: 500; onTriggered: if (!dump.running) dump.running = true }
    Timer { interval: 4000; running: root.anyApp; repeat: true; onTriggered: linkSoon.restart() }
    function reconcile(text) {
        let d
        try { d = JSON.parse(text) } catch (e) { return }
        const nodes = {}, ports = {}, links = {}
        for (const o of d) {
            if (o.type === "PipeWire:Interface:Node") nodes[o.id] = o.info.props
            else if (o.type === "PipeWire:Interface:Port") {
                const p = o.info.props
                const list = ports[p["node.id"]] || (ports[p["node.id"]] = [])
                list.push({ id: o.id, dir: p["port.direction"], ch: p["audio.channel"] || "" })
            } else if (o.type === "PipeWire:Interface:Link") links[o.info["output-port-id"] + ">" + o.info["input-port-id"]] = true
        }
        const ids = Object.keys(nodes)
        for (const ac of appChans) {
            const capId = ids.find(i => nodes[i]["node.name"] === "input.hypr-ch-" + ac.id)
            if (capId === undefined) continue
            const ins = (ports[capId] || []).filter(p => p.dir === "in")
            for (const sid of ids) {
                const p = nodes[sid]
                if (p["media.class"] !== "Stream/Output/Audio") continue
                if ((p["application.name"] || p["node.description"] || p["node.name"]) !== ac.key) continue
                for (const out of (ports[sid] || []).filter(x => x.dir === "out")) {
                    const targets = ins.filter(x => x.ch === out.ch || out.ch === "MONO" || x.ch === "MONO")
                    for (const t of targets)
                        if (!links[out.id + ">" + t.id]) Quickshell.execDetached(["pw-link", String(out.id), String(t.id)])
                }
            }
        }
    }

    // ---- mic activity: is something coming in on the default input
    property bool speaking: false
    readonly property real micLevel: meterPos(micMon.peak || 0)
    PwNodePeakMonitor { id: micMon; node: root.defaultSource; enabled: root.panelOpen }
    Timer { id: micHold; interval: 700; onTriggered: root.speaking = false }
    Connections {
        target: micMon
        function onPeakChanged() {
            if (root.micLevel > 0.3) { root.speaking = true; micHold.restart() }
        }
    }
}
