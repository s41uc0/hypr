pragma Singleton
import QtQuick
import ".."

// The keyboard helpers the panels and controls share.
QtObject {
    // Enter or Space: "press this"
    function activate(e) { return e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space }
    // should `item` show where the focus is: only after a key was used, not after a click
    function ringed(item) { return item.activeFocus && BarAnchor.keyboard }
    // focus the next or previous control from `item`
    function step(item, forward) {
        const n = item.nextItemInFocusChain(forward)
        if (n && n !== item) n.forceActiveFocus()
    }
    // scroll whatever holds the item so it is in view
    function reveal(item) {
        let f = item.parent
        while (f && f.contentY === undefined) f = f.parent
        if (!f) return
        const y = item.mapToItem(f.contentItem, 0, 0).y
        if (y < f.contentY) f.contentY = Math.max(0, y - 8)
        else if (y + item.height > f.contentY + f.height) f.contentY = y + item.height - f.height + 8
    }
}
