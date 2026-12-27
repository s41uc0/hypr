pragma Singleton
import Quickshell
import Quickshell.Hyprland
import QtQuick

// What the bar and the panels know of each other: where on the bar the item of a panel sits, so the
// panel opens under it (also when opened with a key), which item is hovered, and which panel is up.
// Bar items put a BarSlot (controls/BarSlot.qml) in themselves. Panels with neither a slot nor a
// click open at the right edge.
QtObject {
    id: anchor
    // window x of the centre of the item that was clicked, by name
    property var xs: ({})
    // the bar items of a name, one per screen (BarSlot)
    property var slots: ({})
    // a key was used in the open panel: only then do the controls show where the focus is
    property bool keyboard: false
    property bool peek: false    // SUPER is held (shell.qml)
    property string hovered: ""  // the name of the hovered bar item
    property var card: null        // the panel that is up as a hover card
    property var pinnedPanel: null // the panel that is pinned open: no hover cards meanwhile

    function set(name, x) { const o = Object.assign({}, xs); o[name] = x; xs = o }
    function register(name, item) { const o = Object.assign({}, slots); o[name] = (o[name] || []).concat([item]); slots = o }
    function unregister(name, item) { const o = Object.assign({}, slots); o[name] = (o[name] || []).filter(i => i !== item); slots = o }
    function hover(name, on) { if (on) hovered = name; else if (hovered === name) hovered = "" }

    function has(name) { return centre(name) !== undefined }
    // the centre of the item: its slot on the focused screen (where panels appear), else the last click
    function centre(name) {
        const mon = Hyprland.focusedMonitor
        for (const i of (slots[name] || [])) {
            if (i.inRow && !i.visible) continue    // a row does not place what it does not show
            const w = i.QsWindow.window
            if (w && w.screen && (!mon || w.screen.name === mon.name)) return i.mapToItem(null, i.width / 2, 0).x
        }
        return xs[name]
    }
    function left(name, w, screenW) {
        const x = centre(name)
        return x === undefined ? 0 : Math.round(Math.max(6, Math.min(screenW - w - 6, x - w / 2)))
    }
}
