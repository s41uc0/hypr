import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick

// The window every panel under the bar is made of: it opens under the bar item that was clicked
// (BarAnchor, at the right edge otherwise), closes on Escape or a click outside, and takes the
// keyboard. Arrows walk through the controls (any that has activeFocusOnTab and does not use the
// arrow itself), and whatever gets the focus is scrolled into view.
// Set `open` and close in `onDismissed`. Children go inside the frame, within `padding`.
PanelWindow {
    id: win
    property string anchorName: ""
    property bool open: false
    property bool centered: false       // under the middle of the bar instead
    property int padding: 12
    property color background: Theme.bg
    property color frame: Theme.line
    default property alias content: body.data
    signal dismissed()
    signal opened()

    visible: open
    anchors { top: true; left: !centered && BarAnchor.has(anchorName); right: !centered && !BarAnchor.has(anchorName) }
    margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left(anchorName, implicitWidth, win.screen ? win.screen.width : 1280) }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

    HyprlandFocusGrab {
        windows: [win]
        active: win.open
        onCleared: win.dismissed()
    }

    onVisibleChanged: if (visible) { BarAnchor.keyboard = false; keys.forceActiveFocus(); Qt.callLater(win.begin) }

    // focus the first control, then let the panel move it elsewhere (`onOpened`)
    function begin() { focusFirst(); opened() }

    // the first control, unless one has the focus already
    function focusFirst() {
        if (!keys.Window.activeFocusItem || keys.Window.activeFocusItem === keys) step(keys, true)
    }
    // give the keyboard back to the panel after a text field, which may have gone: to the first control
    function takeFocus() { step(keys, true) }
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

    Rectangle {
        anchors.fill: parent
        color: win.background
        border.color: win.frame
        border.width: 1

        FocusScope {
            id: keys
            anchors.fill: parent
            readonly property Item focused: Window.activeFocusItem
            onFocusedChanged: if (focused && focused !== keys) win.reveal(focused)
            Keys.onEscapePressed: win.dismissed()
            // seen before the focused control gets the key, whatever it does with it
            Keys.onShortcutOverride: e => {
                if (![Qt.Key_Shift, Qt.Key_Control, Qt.Key_Alt, Qt.Key_Meta, Qt.Key_Super_L, Qt.Key_Super_R].includes(e.key)) BarAnchor.keyboard = true
            }
            // keys the focused control did not use itself end up here
            Keys.onPressed: e => {
                const down = e.key === Qt.Key_Down || e.key === Qt.Key_Right
                if (!down && e.key !== Qt.Key_Up && e.key !== Qt.Key_Left) return
                win.step(Window.activeFocusItem || keys, down)
                e.accepted = true
            }
            Item {
                id: body
                anchors { fill: parent; margins: win.padding }
            }
        }
    }
}
