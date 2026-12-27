pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pipewire
import QtQuick

// Casting (cast.sh / cast.py): devices found on the network (Chromecast, AirPlay, DLNA) and one running cast.
// The cast itself runs apart from the shell (keep.py): after a restart the shell finds it again.
// What is cast: audio (the system output or a mixer output), a screen, a new virtual screen, or one window.
Item {
    id: root
    property bool panelOpen: false     // the cast panel (CastPanel.qml)
    property var devices: []
    property bool scanning: false
    // the same device announces itself once per protocol: one entry per name, with its protocols
    readonly property var groups: {
        const g = {}, order = []
        for (const d of devices) {
            const k = d.name.trim().toLowerCase()
            if (!g[k]) { g[k] = { name: d.name, devs: [] }; order.push(k) }
            g[k].devs.push(d)
        }
        return order.map(k => g[k])
    }
    // the running cast
    property string castName: ""
    property string castKey: ""        // kind + addr of the device
    readonly property bool casting: castKey !== ""
    property string status: ""          // last message (errors)
    property bool live: false           // cast.py said it is casting; until then the cast is connecting
    readonly property bool connecting: casting && !live
    readonly property bool preparing: connecting   // the mixer's name for it
    readonly property bool castingAudio: casting && castSource.startsWith("audio:")
    // what is being sent, in words (the panel's card)
    readonly property string castWhat: {
        const at = castSource.indexOf(":"), kind = castSource.slice(0, at), src = castSource.slice(at + 1)
        const title = npHeard ? npHeard.title : npPlayer ? npPlayer.trackTitle : ""
        if (kind === "audio") return sourceName(src) + (title ? " · " + title : "")
        if (kind === "window") return castTitle
        if (kind === "monitor") return "new screen, " + monitorSize.replace("x", " × ")
        return Quickshell.screens.length > 1 ? "screen " + src : "this screen"
    }
    function sourceName(src) { return src === "" ? "System output" : ((AudioState.outById(src.slice(9)) || {}).name || src) }

    // the volume of the TV itself (Chromecast only): -1 until the device has told it. Sent only when the user changes it.
    property real tvVolume: -1
    property bool tvMuted: false
    function setTvVolume(v) { if (tvVolume < 0) return; tvVolume = Math.max(0, Math.min(1, v)); volumeSoon.start() }
    function toggleTvMute() { if (tvVolume < 0) return; tvMuted = !tvMuted; caster.write(JSON.stringify({ cmd: "mute", muted: tvMuted }) + "\n") }
    // at most one volume command per 150 ms while the slider is dragged
    Timer { id: volumeSoon; interval: 150; onTriggered: if (caster.running && root.tvVolume >= 0) caster.write(JSON.stringify({ cmd: "volume", level: root.tvVolume }) + "\n") }

    property string mode: "screen"     // screen | monitor | window | audio (the mixer is for audio)
    property string source: Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""   // audio: "" (system output) or a mixer output node; screen: output name; window: its address
    property string monitorSize: "1920x1080"
    property bool metadata: true       // what is playing (title, cover, ...) on the receiver of an audio cast
    property bool spectro: true        // the spectrogram on the receiver of an audio cast (switched live)
    property var windows: []           // the open windows: { address, title, class }
    property string castTitle: ""      // of the window being cast
    function listWindows() { lister.running = true }
    // the cast panel with the window that has the focus picked (SUPER+SHIFT+C)
    property bool pickFocused: false
    property bool typeDevice: false    // opened that way: typing goes into the device field
    signal deviceTyping()
    function showActiveWindow() {
        pickFocused = true; mode = "window"
        typeDevice = true
        if (panelOpen) listWindows(); else panelOpen = true   // opening lists them
        deviceTyping()
    }
    Process {
        id: lister
        command: ["hyprctl", "clients", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const open = JSON.parse(text).filter(c => c.mapped)
                    root.windows = open.map(c => ({ address: c.address, title: c.title || c.class, app: c.class }))
                    const focused = open.find(c => c.focusHistoryID === 0)
                    if (root.pickFocused && focused) root.source = focused.address
                } catch (e) {}
                root.pickFocused = false
                if (root.mode === "window" && !root.windows.some(w => w.address === root.source)) root.source = root.windows.length > 0 ? root.windows[0].address : ""
            }
        }
    }

    // The cast panel and the display panel: one of them at most (each closes the other). which: "cast" | "displays"
    function show(which) {
        if (which === "cast") panelOpen = true
        else DisplayState.panelOpen = true
    }
    function toggle() { panelOpen = !panelOpen }
    // the panel opens on the type used last, with a source that is there
    function prepare() {
        if (mode === "screen" && !Quickshell.screens.some(s => s.name === source)) source = Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
        if (mode === "window") listWindows()
        if (mode === "audio" && source !== "" && !AudioState.cfg.outputs.some(o => "hypr_out_" + o.id === source)) source = ""
    }
    // what to send, chosen in the panel: audio starts at the system output, a screen at the first one
    function setMode(m) {
        if (m === mode) return
        mode = m
        source = m === "screen" && Quickshell.screens.length > 0 ? Quickshell.screens[0].name : ""
        if (m === "window") listWindows()
    }
    function scan() { if (!scanning) { scanning = true; scanner.running = true } }
    onPanelOpenChanged: if (panelOpen) { DisplayState.panelOpen = false; prepare(); scan() } else typeDevice = false
    Connections { target: AudioState; function onPanelOpenChanged() { if (AudioState.panelOpen) root.scan() } }

    readonly property string spec: mode === "audio" ? "audio:" + source : mode === "screen" ? "screen:" + source : mode === "window" ? "window:" + source : "monitor:" + monitorSize

    // Starting a cast while one runs: the same device and an audio channel to an audio channel on a Chromecast (our own receiver
    // page) switches live: cast.py is told the new source and the page reconnects its streams, the TV app stays. Anything else
    // (another device, a screen) stops the running cast first and starts the new one when it has ended.
    property var nextDev: null
    property var castDev: null          // the device of the running cast
    // another audio channel to the device that is cast to now (the channel pills and the mixer's "cast here" button)
    function castHere(src) {
        if (!castingAudio || !castDev) { if (mode === "audio") source = src; return }
        mode = "audio"; source = src; start(castDev)
    }
    function start(d) {
        if (casting && caster.running) {
            const live = d.kind === "chromecast" && castKey === d.kind + d.addr && mode === "audio" && castSource.startsWith("audio:") && !startSoon.running
            if (live) {
                AudioState.castMute("", false)
                castOid = source.startsWith("hypr_out_") ? source.slice(9) : ""
                if (castOid !== "") AudioState.castMute(castOid, true)
                castSource = mode + ":" + source
                sendState()
                caster.write(JSON.stringify({ cmd: "source", mode: spec }) + "\n")
                sendNp()
                return
            }
            nextDev = d
            stop()
            return
        }
        if (casting) { nextDev = d; stop(); return }   // a cast that is starting up: end it, then start this one
        startNow(d)
    }
    function startNow(d) {
        if (mode === "window") {
            if (source === "") return
            castTitle = (windows.find(w => w.address === source) || {}).title || "window"
        }
        castDev = d
        castName = d.name; castKey = d.kind + d.addr; status = ""; live = false; tvVolume = -1
        caster.command = keep.concat("attach", "cast", "--", "sh", Quickshell.shellPath("cast.sh"), "start", d.kind, d.name, d.addr, String(d.port), spec, d.control ? [d.control] : [])
        castOid = mode === "audio" && source.startsWith("hypr_out_") ? source.slice(9) : ""
        if (castOid !== "") AudioState.castMute(castOid, true)
        castSource = mode + ":" + source
        // a screen: the sound goes along (and goes quiet here), through a silent output that becomes the default first
        // a window takes only its own program's sound (cast.py says which, the mixer moves it)
        if (mode === "screen" || mode === "monitor") { AudioState.castRedirect = true; startSoon.restart() } else caster.running = true
    }
    function stop() {
        const unstarted = startSoon.running    // a screen cast that waits for its sound: there is no process to end
        startSoon.stop(); AudioState.castRedirect = false
        if (unstarted) ended()
        else if (caster.running) caster.write("#stop\n")   // ended() when it is gone
        else if (nextDev) nextStart.restart()
    }
    function ended() {
        castKey = ""; castName = ""; castSource = ""; live = false; tvVolume = -1; volumeSoon.stop()
        AudioState.castRedirect = false; AudioState.castMute("", false); AudioState.castApps([]); castOid = ""
        if (nextDev) nextStart.restart()
    }
    // the cast that ends needs a moment to let go of the port (only 8080 is open in the firewall) before the next one starts
    Timer { id: nextStart; interval: 1200; onTriggered: if (root.nextDev) { const x = root.nextDev; root.nextDev = null; root.startNow(x) } }
    Timer { id: startSoon; interval: 1200; onTriggered: caster.running = true }
    property string castOid: ""        // the mixer output being cast ("" for the system output or a screen)
    property string castSource: ""     // mode:source of the running cast

    // ---- the running cast is remembered by its keeper, for a shell that restarts in the middle of it
    readonly property var keep: ["python3", Quickshell.shellPath("keep.py")]
    function sendState() { if (castDev) caster.write("#state " + JSON.stringify({ dev: castDev, source: castSource, title: castTitle }) + "\n") }
    function restore(s) {
        const at = s.source.indexOf(":"), src = s.source.slice(at + 1)
        mode = s.source.slice(0, at); source = src
        castDev = s.dev; castName = s.dev.name; castKey = s.dev.kind + s.dev.addr; castTitle = s.title; castSource = s.source
        castOid = mode === "audio" && src.startsWith("hypr_out_") ? src.slice(9) : ""
        if (mode === "screen" || mode === "monitor") AudioState.castRedirect = true
    }
    Process {
        running: true
        command: root.keep.concat("alive")
        stdout: StdioCollector {
            onStreamFinished: if (text.split("\n").includes("cast")) { caster.command = root.keep.concat("attach", "cast"); caster.running = true }
        }
    }

    // AirPlay needs pairing once: the device shows a PIN that is typed into the panel
    property var pairing: null          // the device being paired, or null
    property bool pinAsked: false
    function pair(d) { status = ""; pinAsked = false; pairing = d; pairer.command = ["sh", Quickshell.shellPath("cast.sh"), "pair", d.addr]; pairer.running = true }
    function sendPin(pin) { pairer.write(pin.trim() + "\n"); pinAsked = false }
    function cancelPair() { pairer.running = false; pairing = null }
    Process {
        id: pairer
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => {
                if (data.startsWith("pin")) root.pinAsked = true
                else if (data === "paired") { root.pairing = null; root.scan() }
                else if (data.startsWith("error")) { root.status = data; root.pairing = null }
            }
        }
        stderr: SplitParser { onRead: data => { if (data.trim() !== "") root.status = data } }
        onRunningChanged: if (!running) { root.pairing = null }
    }

    // the toggles of the receiver page and the type of cast are remembered: kept in the state dir (also across restarts and reboots)
    property bool loaded: false
    FileView {
        id: prefs
        path: Quickshell.statePath("cast.json")
        printErrors: false
        onLoaded: {
            try {
                const d = JSON.parse(text())
                if (typeof d.spectro === "boolean") root.spectro = d.spectro
                if (typeof d.metadata === "boolean") root.metadata = d.metadata
                if (["screen", "monitor", "window", "audio"].includes(d.mode) && !root.casting) root.setMode(d.mode)
            } catch (e) {}
            root.loaded = true
        }
        onLoadFailed: root.loaded = true   // first time: nothing saved yet
    }
    onSpectroChanged: if (loaded) saveSoon.restart()
    onMetadataChanged: if (loaded) saveSoon.restart()
    onModeChanged: if (loaded) saveSoon.restart()
    Timer { id: saveSoon; interval: 300; onTriggered: prefs.setText(JSON.stringify({ spectro: root.spectro, metadata: root.metadata, mode: root.mode })) }

    Process {
        id: scanner
        command: ["sh", Quickshell.shellPath("cast.sh"), "scan"]
        stdout: StdioCollector {
            onStreamFinished: { try { const d = JSON.parse(text); if (JSON.stringify(d) !== JSON.stringify(root.devices)) root.devices = d } catch (e) {} root.scanning = false }
        }
        onExited: root.scanning = false
    }
    // What is playing in the channel that is cast (MPRIS), for the receiver page: the output's own programs, or for the system
    // output the programs that run; the one that plays wins. Sent to cast.py as a json line whenever it changes.
    readonly property string npChannel: !castingAudio ? "" : castOid === "" ? "System output" : ((AudioState.outById(castOid) || {}).name || "")
    // Who is really sounding in the cast channel: the level of every program of it (above -50 dB, held for 1.5 s). The player's
    // data is only shown when it is the source: a playing player, or a paused one while nothing else in the channel sounds.
    readonly property var npKeys: {
        if (!castingAudio) return []
        const o = castOid === "" ? AudioState.cfg.system : AudioState.outById(castOid)
        return o ? o.channels.filter(ch => ch.kind === "app").map(ch => ch.key) : []
    }
    readonly property var npNodes: AudioState.playbacks.filter(n => npKeys.includes(AudioState.appName(n)))
    property var npLevels: ({})        // node id -> when it last sounded
    property var activeKeys: []        // programs of the channel that sound now
    Instantiator {
        model: root.npNodes
        delegate: PwNodePeakMonitor {
            required property var modelData
            node: modelData
            enabled: true
            onPeakChanged: if (peak > 0.00316) root.npLevels[modelData.id] = Date.now()
        }
    }
    Timer {
        interval: 250; running: root.castingAudio; repeat: true
        onTriggered: {
            const now = Date.now(), act = []
            for (const n of root.npNodes) if (now - (root.npLevels[n.id] || 0) < 1500) { const k = AudioState.appName(n); if (!act.includes(k)) act.push(k) }
            if (act.join("|") !== root.activeKeys.join("|")) root.activeKeys = act
        }
    }
    readonly property var npPlayer: {
        if (npKeys.length === 0) return null
        let found = null
        for (const k of npKeys) {
            const p = AudioState.playerFor(k)
            if (!p) continue
            if (p.isPlaying) return p
            if (!found) found = p
        }
        // nobody of the players plays: another program sounding in the channel is the source, so no player data;
        // when nothing else sounds the (paused) player that was last active stays on the screen
        const other = activeKeys.some(k => { const p = AudioState.playerFor(k); return !p || !p.isPlaying })
        return other ? null : found
    }
    // The song automatic recognition hears in what is cast, unless a playing program says itself what (title and
    // artist; a radio stream often names only the station). The same channel, or for the system output a mixer output
    // that plays into it.
    readonly property var npHeard: {
        const h = SongState.heard, p = npPlayer
        if (!h || !castingAudio || (p && p.isPlaying && p.trackTitle && p.trackArtist)) return null
        const cast = castOid === "" ? "system" : "hypr_out_" + castOid
        if (h.channel === cast) return h
        return cast === "system" && AudioState.cfg.system.channels.some(ch => ch.kind === "out" && !ch.muted && "hypr_out_" + ch.key === h.channel) ? h : null
    }
    function npObject() {
        const h = npHeard, p = npPlayer
        if (h) return { channel: npChannel, title: h.title, artist: h.artist, album: "", art: h.cover, spectro: spectro, metadata: metadata, playing: true, pos: 0, len: 0 }
        return { channel: npChannel, title: p ? p.trackTitle : "", artist: p ? p.trackArtist : "", album: p ? p.trackAlbum : "",
                 art: p ? String(p.trackArtUrl || "") : "", spectro: spectro, metadata: metadata, playing: p ? p.isPlaying : false, pos: p ? p.position : 0, len: p ? p.length : 0 }
    }
    readonly property string npKey: { const o = npObject(); return [o.channel, o.title, o.artist, o.album, o.art, o.playing, o.spectro, o.metadata].join("\u0001") }
    function sendNp() { if (caster.running) caster.write(JSON.stringify(npObject()) + "\n") }
    onNpKeyChanged: sendNp()
    Timer { interval: 3000; running: root.casting && root.npPlayer !== null; repeat: true; onTriggered: root.sendNp() }   // the position moves on

    Process {
        id: caster
        stdinEnabled: true
        stdout: SplitParser {
            onRead: data => {
                if (data.startsWith("#state ")) root.restore(JSON.parse(data.slice(7)))
                else if (data.startsWith("casting")) root.live = true
                else if (data.startsWith("apps ")) AudioState.castApps(JSON.parse(data.slice(5)))
                else if (data.startsWith("error")) root.status = data
                else if (data.startsWith("volume ")) {
                    if (volumeSoon.running) return   // the user's own change is on its way
                    const f = data.split(" ")
                    root.tvVolume = Number(f[1]); root.tvMuted = f[2] === "1"
                }
            }
        }
        // cast.py also logs there ("player:" from the TV's page, "note:"): only the rest is something to show
        stderr: SplitParser { onRead: data => { if (data.trim() !== "" && !/^(player|note):/.test(data)) root.status = data } }
        onRunningChanged: if (!running) root.ended(); else if (root.castSource !== "") { root.sendState(); root.sendNp() }
    }
    Timer { interval: 600000; running: root.panelOpen; repeat: true; onTriggered: root.scan() }
}
