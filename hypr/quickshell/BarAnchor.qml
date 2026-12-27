pragma Singleton
import QtQuick

// Where on the bar the item that opened a panel sits (window x of its centre), so the panel pops up under it.
// Panels opened with a key fall back to the right edge when nothing was clicked.
QtObject {
    property var xs: ({})
    // a key was used in the open panel: only then do the controls show where the focus is
    property bool keyboard: false
    property bool peek: false    // SUPER is held (shell.qml)
    function set(name, x) { const o = Object.assign({}, xs); o[name] = x; xs = o }
    function has(name) { return xs[name] !== undefined }
    function left(name, w, screenW) {
        return has(name) ? Math.max(6, Math.min(screenW - w - 6, xs[name] - w / 2)) : 0
    }
}
