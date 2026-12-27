pragma Singleton
import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import QtQuick

// Monitors (hyprctl monitors all) and the changes DisplayPanel.qml makes to them.
// Changes are applied at runtime (hyprctl eval hl.monitor) and remembered per set of screens: every
// screen has an id (a hash of make, model and serial, since DVI-I-1 and DVI-I-2 depend on the plug
// order), the set is a hash of those ids, and when the same set is attached again its layout (position,
// mode, scale, rotation, mirror, on/off) is put back. Saved in the quickshell state dir, displays.json.
Scope {
    id: root
    property bool panelOpen: false
    // [{ id, name, desc, mode, modes, scale, transform, disabled, mirror, headless, x, y, w, h }] in left to right order
    property var monitors: []
    readonly property int enabledCount: monitors.filter(m => !m.disabled).length
    // several outputs attached: without that there is nothing to arrange
    readonly property bool multi: monitors.length > 1

    // set key -> { screen id -> { mode, scale, transform, x, y, disabled, mirror (a screen id or "") } }
    property var saved: ({})
    property string setKey: ""
    property string restoredKey: ""
    // the left to right order of the screens as they were last arranged (a mirror or an off screen has no place of its own)
    property var layoutOrder: []
    // the primary screen of this set of screens (its id, or ""): workspace 1, the others count on from it,
    // and the notifications show there. Saved with the layout, under the key _primary.
    property string primaryId: ""
    // workspaces forced onto a screen with CTRL+SUPER+<n>: workspace number -> screen id. Saved with
    // the layout, under _ws, so the dock brings them back.
    property var wsAssign: ({})
    // the same as screen names, for the screens in use now
    readonly property var wsOverrides: {
        const out = {}
        for (const n of Object.keys(wsAssign)) {
            const m = placed.find(o => o.id === wsAssign[n])
            if (m) out[n] = m.name
        }
        return out
    }
    readonly property string assignKey: JSON.stringify(wsOverrides)
    onAssignKeyChanged: { syncScreens(); rearrange.restart() }
    readonly property string primaryName: {
        const m = monitors.find(o => o.id === primaryId && !o.disabled)
        return m ? m.name : ""
    }
    readonly property var primaryScreen: primaryName === "" ? null : (Quickshell.screens.find(s => s.name === primaryName) || null)
    // The screens in use in workspace order: workspace k belongs to screen k, so the primary is first,
    // then the others from left to right. hyprland.lua gets it as screen_order and pins the workspaces.
    readonly property string orderKey: {
        const names = placed.slice().sort((a, b) => a.x - b.x).map(m => m.name)
        const p = names.indexOf(primaryName)
        if (p > 0) names.unshift(names.splice(p, 1)[0])
        return names.join("\n")
    }
    onOrderKeyChanged: { syncScreens(); rearrange.restart() }
    function syncScreens(more) {
        const names = orderKey === "" ? [] : orderKey.split("\n")
        const forced = Object.keys(wsOverrides).map(n => "[" + n + "] = " + JSON.stringify(wsOverrides[n]))
        Quickshell.execDetached(["hyprctl", "eval", "screen_order = {" + names.map(n => JSON.stringify(n)).join(", ") + "}\n"
            + "ws_override = {" + forced.join(", ") + "}\n" + (more || "")])
    }
    // screens about to go away (off or mirrored): their bar lets go of the capture first, because
    // Quickshell 0.3.2 segfaults when the screen of a ScreencopyView disappears under it
    property var releasing: []
    property string pending: ""
    property double lastEmit: 0

    // A change that can leave the user unable to see is on trial until "Keep it": it is not saved, and it
    // goes back by itself when the countdown ends. { before (the layout before the first unkept change),
    // order, list (what keep saves) }. `before` is also in displays.json (_trial), so a shell that
    // restarts or crashes during the countdown puts it back.
    property var trial: null
    readonly property bool unkept: trial !== null
    property int secondsLeft: 0
    Timer { id: countdown; interval: 1000; repeat: true; onTriggered: if (--root.secondsLeft <= 0) root.revert() }

    function refresh() { query.running = true }

    function hash(s) {
        let h = 0x811c9dc5
        for (let i = 0; i < s.length; i++) h = Math.imul(h ^ s.charCodeAt(i), 0x01000193) >>> 0
        return h.toString(16).padStart(8, "0")
    }

    Connections {
        target: Hyprland
        function onRawEvent(e) {
            if (/^monitor(added|removed)/.test(e.name)) refresh.restart()
            // a reload puts the monitor rules of hyprland.lua back: put the saved layout back after it
            else if (e.name === "configreloaded") {
                refresh.restart()
                // the reload ran hyprland.lua again, which forgot the order and the pinned workspaces
                root.syncScreens()
                rearrange.restart()
                // not the one a layout of ours may raise itself: that would restore, apply, reload, ...
                // a trial ends here too: what is saved is the layout from before it
                if (Date.now() - root.lastEmit > 5000) { root.endTrial(); root.restoredKey = ""; restoreSoon.restart() }
            }
        }
    }
    Timer { id: refresh; interval: 400; onTriggered: root.refresh() }
    // a dock's screens arrive one after the other: restore once the set has stopped changing
    // the layout that takes a screen away goes out once its capture has been released
    Timer { id: sendSoon; interval: 800; onTriggered: { Quickshell.execDetached(["hyprctl", "eval", root.pending]); root.pending = ""; refresh.restart() } }
    Timer { id: unrelease; interval: 5000; onTriggered: root.releasing = [] }
    Timer { id: restoreSoon; interval: 2000; onTriggered: root.restore() }
    Timer { id: rearrange; interval: 1000; onTriggered: Quickshell.execDetached(["hyprctl", "eval", "arrange_workspaces()"]) }
    Component.onCompleted: root.refresh()
    // the display panel and the cast panel: one of them at most
    onPanelOpenChanged: if (panelOpen) { CastState.panelOpen = false; root.refresh() }

    FileView {
        id: store
        path: Quickshell.statePath("displays.json")
        printErrors: false
        onLoaded: { try { root.saved = JSON.parse(text()) } catch (e) {} }
    }

    Process {
        id: query
        command: ["hyprctl", "monitors", "all", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                let list = []
                try { list = JSON.parse(text) } catch (e) { return }
                // cast-window (cast.py) is the cast's own: no layout, no remembered state (a switched off one of before
                // would switch it off as it appears, and there would be nothing to record)
                list = list.filter(m => m.name !== "cast-window")
                list.sort((a, b) => a.x - b.x)
                // two identical screens without a serial get a counter, in the order of their names
                const seen = {}
                const ids = {}
                for (const m of list.slice().sort((a, b) => a.name.localeCompare(b.name))) {
                    const base = root.hash([m.make, m.model, m.serial].join("|"))
                    seen[base] = (seen[base] || 0) + 1
                    ids[m.name] = seen[base] > 1 ? base + "-" + seen[base] : base
                }
                // hyprland says which screen is mirrored by its id
                const nameOf = {}
                for (const m of list) nameOf[m.id] = m.name
                const next = list.map(m => ({
                    id: ids[m.name],
                    name: m.name,
                    desc: m.description,
                    mode: m.width + "x" + m.height + "@" + m.refreshRate.toFixed(2),
                    modes: m.availableModes.map(s => s.replace("Hz", "")),
                    scale: m.scale,
                    transform: m.transform,
                    disabled: m.disabled,
                    mirror: m.mirrorOf && m.mirrorOf !== "none" ? (nameOf[m.mirrorOf] || m.mirrorOf) : "",
                    // a virtual screen (hyprctl output create headless): the only kind that can be removed
                    headless: m.hardwareDetails?.backend === "headless",
                    x: m.x, y: m.y, w: m.width, h: m.height
                }))
                if (JSON.stringify(next) !== JSON.stringify(root.monitors)) root.monitors = next
                // a screen came or went during a trial: the ones that are left go back
                const names = l => l.map(m => m.name).sort().join()
                if (root.trial && names(next) !== names(root.trial.before)) root.revert()
                const key = root.keyOf(root.monitors)
                if (key !== root.setKey) {
                    root.setKey = key
                    root.restoredKey = ""
                    root.primaryId = (root.saved[key] && root.saved[key]._primary) || ""
                    root.wsAssign = (root.saved[key] && root.saved[key]._ws) || {}
                    restoreSoon.restart()
                }
            }
        }
    }

    function keyOf(list) { return hash(list.map(m => m.id).sort().join(",")) }
    function find(name) { return monitors.find(m => m.name === name) }

    // the size a screen takes in the layout: scaled, and swapped when it is turned on its side
    function logicalWidth(m) {
        const d = m.mode.match(/^(\d+)x(\d+)/)
        const w = d ? parseInt(d[1]) : m.w, h = d ? parseInt(d[2]) : m.h
        return Math.round((m.transform % 2 === 1 ? h : w) / m.scale)
    }

    function logicalHeight(m) {
        const d = m.mode.match(/^(\d+)x(\d+)/)
        const w = d ? parseInt(d[1]) : m.w, h = d ? parseInt(d[2]) : m.h
        return Math.round((m.transform % 2 === 1 ? w : h) / m.scale)
    }

    // the screens that have a place in the layout (not off, not a mirror)
    readonly property var placed: monitors.filter(m => !m.disabled && !m.mirror)

    // Where a screen dropped at (x, y), in layout pixels, ends up: against a side of another screen,
    // never apart from the others or on top of one, its edge lined up with theirs when it is close.
    function snapTo(name, x, y) {
        const me = find(name)
        const w = logicalWidth(me), h = logicalHeight(me)
        const others = placed.filter(o => o.name !== name).map(o => ({ x: o.x, y: o.y, w: logicalWidth(o), h: logicalHeight(o) }))
        if (others.length === 0) return { x: x, y: y }
        const near = (v, targets) => { let best = v, d = 40; for (const t of targets) if (Math.abs(t - v) < d) { d = Math.abs(t - v); best = t } return best }
        const clamp = (v, lo, hi) => Math.max(lo, Math.min(hi, v))
        const free = (cx, cy) => others.every(o => cx >= o.x + o.w || cx + w <= o.x || cy >= o.y + o.h || cy + h <= o.y)
        let best = null, bd = Infinity
        for (const o of others) {
            // beside it: x is fixed, y slides along it; above or below: the other way round
            const sides = [
                { cx: o.x + o.w, cy: near(clamp(y, o.y - h + 1, o.y + o.h - 1), [o.y, o.y + o.h - h]) },
                { cx: o.x - w,   cy: near(clamp(y, o.y - h + 1, o.y + o.h - 1), [o.y, o.y + o.h - h]) },
                { cy: o.y + o.h, cx: near(clamp(x, o.x - w + 1, o.x + o.w - 1), [o.x, o.x + o.w - w]) },
                { cy: o.y - h,   cx: near(clamp(x, o.x - w + 1, o.x + o.w - 1), [o.x, o.x + o.w - w]) }
            ]
            for (const c of sides) {
                const d = Math.hypot(c.cx - x, c.cy - y)
                if (d < bd && free(c.cx, c.cy)) { bd = d; best = c }
            }
        }
        return best ? { x: best.cx, y: best.cy } : { x: me.x, y: me.y }
    }

    // a screen dragged in the map: the layout shifts so the top left is 0,0; remembered like any change
    function drop(name, x, y) {
        const p = snapTo(name, x, y)
        const pos = {}
        for (const m of placed) pos[m.name] = m.name === name ? p : { x: m.x, y: m.y }
        const minX = Math.min(...Object.values(pos).map(v => v.x)), minY = Math.min(...Object.values(pos).map(v => v.y))
        const list = monitors.map(m => pos[m.name] ? Object.assign({}, m, { x: pos[m.name].x - minX, y: pos[m.name].y - minY }) : Object.assign({}, m))
        const order = list.slice().sort((a, b) => a.x - b.x).map(m => m.name)
        change(list)
        layoutOrder = order
        monitors = list.slice().sort((a, b) => a.x - b.x)   // the map follows at once, the query confirms
        // workspace 1 goes to the new leftmost screen (hyprland.lua), once the layout has settled
        rearrange.restart()
    }

    // does screen m already show what e asks for (scales are floats: compared with a margin)
    function sameAs(m, e) {
        return m.disabled === e.disabled && (e.disabled || (m.mode === e.mode && Math.abs(m.scale - e.scale) < 0.01
            && m.transform === e.transform && m.mirror === e.mirror && (e.mirror || (m.x === e.x && m.y === e.y))))
    }

    function rule(e) {
        const q = JSON.stringify(e.name)
        if (e.disabled) return "hl.monitor({ output = " + q + ", disabled = true })\n"
        return "hl.monitor({ output = " + q + ", disabled = false, mode = " + JSON.stringify(e.mode)
            + ", position = " + JSON.stringify(e.mirror ? "auto" : e.x + "x" + e.y)
            + ", scale = " + e.scale + ", transform = " + e.transform
            + ", mirror = " + JSON.stringify(e.mirror || "none") + " })\n"
    }

    // Sends a layout to hyprland (an enabled screen says disabled = false and mirror = "none": without them a rule does not turn a screen back on or end a mirror): `entries` is [{ name, mode, scale, transform, x, y, disabled, mirror (a name) }].
    // Only the screens that change are sent (all of them with `force`): every rule makes hyprland modeset
    // that screen, and a DisplayLink screen does not like many of those at once.
    function emit(entries, force) {
        let code = ""
        // when a screen goes on or off or starts or stops mirroring, hyprland lays all of them out again from
        // the rules it has: then every screen is sent, not only the ones that changed
        const all = force || entries.some(e => { const m = find(e.name); return m.disabled !== e.disabled || m.mirror !== e.mirror })
        for (const e of entries) {
            if (!all && sameAs(find(e.name), e)) continue
            code += rule(e)
        }
        if (code === "") return
        lastEmit = Date.now()
        const leaving = entries.filter(e => { const m = find(e.name); return (e.disabled && !m.disabled) || (e.mirror && !m.mirror) }).map(e => e.name)
        if (leaving.length > 0) {
            releasing = releasing.concat(leaving)
            pending += code
            sendSoon.restart()
            unrelease.restart()
        } else {
            Quickshell.execDetached(["hyprctl", "eval", code])
        }
        refresh.restart()
    }

    // Applies a full layout: `changes` maps a monitor name to the fields to override. Enabled monitors
    // that are not mirrors go left to right in their current order, top aligned. Remembered for this set of screens.
    function apply(changes, order) {
        // the order the screens were last arranged in, with new ones last
        const known = layoutOrder.filter(n => find(n))
        const base = known.concat(monitors.map(m => m.name).filter(n => !known.includes(n)))
        const list = (order || base).map(n => Object.assign({}, find(n), changes[n] || {}))
        for (const m of monitors) if (!list.some(l => l.name === m.name)) list.push(Object.assign({}, m, changes[m.name] || {}))
        // never leave the user without a screen
        if (!list.some(m => !m.disabled)) return
        let x = 0
        for (const m of list) {
            m.y = 0
            if (m.disabled || m.mirror) { m.x = 0; continue }
            m.x = x
            x += logicalWidth(m)
        }
        // another set or order of screens in use: workspace 1 goes to the leftmost one again (hyprland.lua)
        const lineup = l => l.filter(m => !m.disabled && !m.mirror).sort((a, b) => a.x - b.x).map(m => m.name).join()
        const before = lineup(monitors.map(m => Object.assign({}, m)))
        change(list)
        layoutOrder = list.map(m => m.name)
        if (lineup(list) !== before) rearrange.restart()
    }

    // a change made by hand: saved at once, unless it (or one before it) is on trial
    function change(list) {
        const risky = list.some(e => {
            const m = find(e.name)
            return m.disabled !== e.disabled || (!e.disabled && (m.mode !== e.mode || Math.abs(m.scale - e.scale) >= 0.01
                || m.transform !== e.transform || m.mirror !== e.mirror))
        })
        let next = trial
        if (risky && !next) {
            // a restore still waiting would undo the change
            restoreSoon.stop()
            next = {
                key: setKey,
                order: layoutOrder.length > 0 ? layoutOrder.slice() : monitors.map(m => m.name),
                before: monitors.map(m => ({ name: m.name, mode: m.mode, scale: m.scale, transform: m.transform,
                                             x: m.x, y: m.y, disabled: m.disabled, mirror: m.mirror }))
            }
            write(Object.assign({}, saved, { _trial: next }))
        }
        emit(list)
        if (!next) { remember(list); return }
        if (risky) { secondsLeft = 10; countdown.restart() }
        trial = Object.assign({}, next, { list: list })
    }

    function write(all) {
        saved = all
        store.setText(JSON.stringify(saved, null, 1))
    }

    function endTrial() {
        countdown.stop()
        trial = null
        if (!saved._trial) return
        const all = Object.assign({}, saved)
        delete all._trial
        write(all)
    }

    function keep() {
        if (!trial) return
        const list = trial.list
        endTrial()
        remember(list)
    }

    function revert() {
        const t = trial
        if (!t) return
        endTrial()
        putBack(t)
    }

    // the layout from before a trial
    function putBack(t) {
        // hyprland keeps the rule of a screen that left: without this it comes back with the unkept one
        const gone = t.before.filter(e => !find(e.name)).map(rule).join("")
        if (gone !== "") Quickshell.execDetached(["hyprctl", "eval", gone])
        const entries = t.before.filter(e => find(e.name)).map(e => Object.assign({}, e))
        if (entries.length === 0) return
        // never leave the user without a screen
        const none = !entries.some(e => !e.disabled)
        for (const e of entries) {
            if (none) e.disabled = false
            if (none || (e.mirror && !find(e.mirror))) e.mirror = ""
        }
        // a change that is still on its way out (or not reported back yet) makes `monitors` out of date:
        // drop what is waiting and send every screen
        const stale = sendSoon.running || Date.now() - lastEmit < 1500
        sendSoon.stop()
        pending = ""
        emit(entries, stale)
        layoutOrder = t.order
        rearrange.restart()
    }

    function remember(list) {
        const set = {}
        for (const m of list) {
            const target = m.mirror ? list.find(o => o.name === m.mirror) : null
            set[m.id] = { mode: m.mode, scale: m.scale, transform: m.transform, x: m.x, y: m.y,
                          disabled: m.disabled, mirror: target ? target.id : "" }
        }
        if (primaryId !== "") set._primary = primaryId
        if (Object.keys(wsAssign).length > 0) set._ws = wsAssign
        const all = Object.assign({}, saved)
        all[keyOf(list)] = set
        delete all._trial
        write(all)
    }

    // the saved layout of the screens that are attached now, if there is one and it is not what they show
    function restore() {
        // the shell went away during a trial
        const t = saved._trial
        if (t && !trial && t.key === setKey) {
            restoredKey = setKey
            endTrial()
            putBack(t)
            return
        }
        const set = saved[setKey]
        if (!set || monitors.length < 2 || restoredKey === setKey) return
        const byId = {}
        for (const m of monitors) byId[m.id] = m
        const entries = []
        for (const m of monitors) {
            const s = set[m.id]
            if (!s) return
            const target = s.mirror ? byId[s.mirror] : null
            entries.push({ name: m.name, mode: m.modes.includes(s.mode) ? s.mode : m.mode, scale: s.scale, transform: s.transform,
                           x: s.x, y: s.y, disabled: s.disabled && !m.headless,   // a new virtual screen is made to be used
                           mirror: target ? target.name : "" })
        }
        const same = entries.every(e => sameAs(find(e.name), e))
        restoredKey = setKey
        if (primaryId !== "") rearrange.restart()
        layoutOrder = entries.slice().sort((a, b) => a.x - b.x).map(e => e.name)
        if (same) return
        emit(entries)
        // workspace 1 on the leftmost screen again (hyprland.lua), once the layout has settled
        rearrange.restart()
    }

    // what is saved for this set of screens besides the layout: the primary and the forced workspaces
    function saveExtras() {
        const all = Object.assign({}, saved)
        const set = Object.assign({}, all[setKey] || {})
        if (primaryId !== "") set._primary = primaryId; else delete set._primary
        if (Object.keys(wsAssign).length > 0) set._ws = wsAssign; else delete set._ws
        all[setKey] = set
        write(all)
    }

    // the primary screen: click again to have none (then the leftmost gets workspace 1)
    function setPrimary(name) {
        const m = find(name)
        if (!m || m.disabled) return
        primaryId = primaryId === m.id ? "" : m.id
        saveExtras()
        rearrange.restart()
    }

    // CTRL+SUPER+<n>: workspace n is forced onto the focused screen, and stays assigned to it
    function assign(n) {
        const f = Hyprland.focusedMonitor
        const m = f ? find(f.name) : undefined
        if (!m || m.disabled || m.mirror) return
        wsAssign = Object.assign({}, wsAssign, { [n]: m.id })
        saveExtras()
        // the order and the forced list first, then the pin, then n shown here
        syncScreens("arrange_workspaces()\nbring_workspace(" + n + ", " + JSON.stringify(m.name) + ")")
    }

    // back to workspace k on screen k
    function resetAssignments() {
        wsAssign = ({})
        saveExtras()
        rearrange.restart()
    }

    // a virtual screen can be removed, as long as another screen stays in use
    function removable(name) {
        const m = find(name)
        return !!m && m.headless && placed.some(o => o.name !== name)
    }

    property var removing: []
    function remove(name) {
        if (!removable(name) || removing.includes(name)) return
        removing = removing.concat(name)
        // like a screen that goes off: its bar lets go of the capture first
        releasing = releasing.concat(name)
        removeSoon.restart()
        unrelease.restart()
    }
    Timer {
        id: removeSoon
        interval: 800
        onTriggered: {
            // hyprland does not find a switched off output to remove it: on first
            for (const n of root.removing) Quickshell.execDetached(["sh", "-c",
                'hyprctl eval "hl.monitor({ output = \\"$0\\", mode = \\"preferred\\", position = \\"auto-right\\", scale = 1, disabled = false })"; sleep 1; hyprctl output remove "$0"', n])
            root.removing = []
            refresh.restart()
        }
    }

    function toggle(name) { apply({ [name]: { disabled: !find(name).disabled, mirror: "" } }) }

    function setMode(name, mode) { apply({ [name]: { mode: mode } }) }

    function setScale(name, s) { apply({ [name]: { scale: Math.max(0.5, Math.min(3, Math.round(s * 100) / 100)) } }) }

    // quarter turns: 0 normal, 1 on its side, 2 upside down, 3 on its other side
    function rotate(name) { apply({ [name]: { transform: (find(name).transform + 1) % 4 } }) }

    // the arrow keys on the map: left and right change places with the neighbour, up and down put the
    // screen above or below the one next to it
    function nudge(name, dx, dy) {
        if (dx !== 0) { move(name, dx); return }
        const me = find(name)
        const others = placed.filter(o => o.name !== name)
        if (!me || others.length === 0) return
        const o = others.reduce((a, b) => Math.abs(b.x - me.x) < Math.abs(a.x - me.x) ? b : a)
        drop(name, o.x, dy < 0 ? o.y - logicalHeight(me) : o.y + logicalHeight(o))
    }

    function move(name, dir) {
        const order = monitors.map(m => m.name)
        const i = order.indexOf(name), j = i + dir
        if (j < 0 || j >= order.length) return
        order.splice(j, 0, order.splice(i, 1)[0])
        apply({}, order)
        // workspace 1 goes to the new leftmost screen (hyprland.lua), once the layout has settled
        rearrange.restart()
    }

    // mirror: show `name` as a copy of the first other enabled screen; off: extend again
    function toggleMirror(name) {
        const m = find(name)
        const other = monitors.find(o => o.name !== name && !o.disabled && !o.mirror)
        if (m.mirror) apply({ [name]: { mirror: "" } })
        else if (other) apply({ [name]: { mirror: other.name, disabled: false } })
    }

    function extendAll() {
        const c = {}
        for (const m of monitors) c[m.name] = { disabled: false, mirror: "" }
        apply(c)
    }

    function mirrorAll() {
        const first = monitors.find(m => !m.disabled) || monitors[0]
        const c = {}
        for (const m of monitors) c[m.name] = m.name === first.name ? { disabled: false, mirror: "" } : { disabled: false, mirror: first.name }
        apply(c)
    }

    // only this screen on, the others off
    function only(name) {
        const c = {}
        for (const m of monitors) c[m.name] = { disabled: m.name !== name, mirror: "" }
        apply(c)
    }
}
