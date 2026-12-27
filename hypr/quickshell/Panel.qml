import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import "controls"

// The window every panel under the bar is made of (the plan's BarPanel). It opens under its bar item
// (BarAnchor, at the right edge otherwise) in two ways:
//  - pinned (`open`): takes the keyboard, closes on Escape or a click outside. Arrows walk through the
//    controls (any that has activeFocusOnTab and does not use the arrow itself), and whatever gets the
//    focus is scrolled into view.
//  - as a hover card (`hoverable`, and the pointer on its bar item): no keyboard, no focus grab; it
//    goes a moment after the pointer leaves. `pin()` (also a click on its empty space) asks to pin it.
// Set `open` and close in `onDismissed`. Children go inside the frame, within `padding`.
PanelWindow {
    id: win
    property string anchorName: ""
    property bool open: false           // pinned
    property bool hoverable: false
    property bool centered: false       // under the middle of the bar instead
    property int padding: 12
    property color background: Theme.bg
    property color frame: Theme.border
    default property alias content: body.data
    readonly property bool pinned: open
    readonly property bool shown: open || hovering
    readonly property bool hovering: asCard
    signal dismissed()
    signal opened()                     // pinned open, the first control focused
    signal pinRequested()               // a hover card was clicked: set the state that `open` follows

    function pin() { if (!open) pinRequested() }

    visible: shown
    // on the focused screen: chosen while it is hidden and kept while it is up, so its place and size
    // are worked out for the screen it is really on (a panel may name its own screen instead)
    property var picked: Quickshell.screens[0] || null
    screen: picked
    Binding {
        target: win; property: "picked"; when: !win.shown; restoreMode: Binding.RestoreNone
        value: Quickshell.screens.find(s => Hyprland.focusedMonitor && s.name === Hyprland.focusedMonitor.name) || Quickshell.screens[0] || null
    }
    anchors { top: true; left: !centered && BarAnchor.has(anchorName); right: !centered && !BarAnchor.has(anchorName) }
    property real slotLeft: 0
    function place() { slotLeft = BarAnchor.left(anchorName, implicitWidth, win.screen ? win.screen.width : 1280) }
    margins { top: Theme.barHeight + 4; right: 6; left: win.slotLeft }
    onImplicitWidthChanged: place()
    onScreenChanged: place()
    // a new scale or mode changes how wide the screen is: move back under the bar item (and on the
    // screen) once the bar has been laid out again
    readonly property int screenWidth: screen ? screen.width : 0
    onScreenWidthChanged: replace.restart()
    Timer { id: replace; interval: 400; onTriggered: win.place() }
    Component.onCompleted: { place(); if (open) { BarAnchor.pinnedPanel = win; Qt.callLater(win.takeKeyboard) } }
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: open ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

    // ---- the hover card
    property bool asCard: false
    // just closed: no card while the pointer stays on the item (it only reports so once the grab has
    // let go, and may flicker meanwhile: unblocked after it has been away for a moment)
    property bool blocked: false
    Timer { id: unblock; interval: Theme.hoverClose; onTriggered: win.blocked = false }
    readonly property bool wanted: hoverable && anchorName !== ""
        && (BarAnchor.hovered === anchorName || (shown && over.hovered))
    onWantedChanged: {
        if (wanted) {
            unblock.stop()
            closeTimer.stop()
            if (!asCard && !open && !blocked) openTimer.restart()
        } else {
            openTimer.stop()
            if (blocked) unblock.restart()
            if (asCard) closeTimer.restart()
        }
    }
    Timer {
        id: openTimer
        interval: Theme.hoverOpen
        onTriggered: if (!BarAnchor.pinnedPanel && !win.open) { BarAnchor.card = win; win.asCard = true }
    }
    Timer { id: closeTimer; interval: Theme.hoverClose; onTriggered: win.asCard = false }
    // one card at a time, and none beside a pinned panel
    Connections {
        target: BarAnchor
        function onCardChanged() { if (BarAnchor.card !== win) win.asCard = false }
        function onPinnedPanelChanged() { if (BarAnchor.pinnedPanel) { openTimer.stop(); win.asCard = false } }
        function onXsChanged() { if (win.shown) win.place() }
    }
    onAsCardChanged: if (!asCard && BarAnchor.card === win) BarAnchor.card = null

    onOpenChanged: {
        openTimer.stop(); closeTimer.stop()
        if (open) {
            BarAnchor.pinnedPanel = win
            asCard = false
            Qt.callLater(win.takeKeyboard)
        } else {
            asCard = false
            closePopups(null)
            if (BarAnchor.pinnedPanel === win) BarAnchor.pinnedPanel = null
            blocked = true
            if (!wanted) unblock.restart()
        }
    }
    onShownChanged: if (shown) { place(); appear.restart() }
    onVisibleChanged: if (visible) { place(); if (open) Qt.callLater(win.takeKeyboard) }

    // ---- the dropdown lists open in this panel: part of the focus grab, or a click in one closes the panel
    property var dropdowns: []
    function addDropdown(d) { if (!dropdowns.includes(d)) dropdowns = dropdowns.concat([d]) }
    function removeDropdown(d) { dropdowns = dropdowns.filter(x => x !== d) }
    function closePopups(except) { for (const d of dropdowns.slice()) if (d !== except) d.close() }

    HyprlandFocusGrab {
        windows: [win].concat(win.dropdowns.map(d => d.popup))
        active: win.open
        onCleared: win.dismissed()
    }

    function takeKeyboard() {
        if (!open || !visible) return
        BarAnchor.keyboard = false
        keys.forceActiveFocus()
        Qt.callLater(win.begin)
    }
    // focus the first control, then let the panel move it elsewhere (`onOpened`)
    function begin() { focusFirst(); opened() }

    // the first control, unless one has the focus already
    function focusFirst() {
        if (!keys.Window.activeFocusItem || keys.Window.activeFocusItem === keys) step(keys, true)
    }
    // give the keyboard back to the panel after a text field, which may have gone: to the first control
    function takeFocus() { step(keys, true) }
    function step(item, forward) { Nav.step(item, forward) }
    function reveal(item) { Nav.reveal(item) }

    Rectangle {
        id: box
        anchors.fill: parent
        color: win.background
        border.color: win.frame
        border.width: 1

        transform: Translate { id: slide }
        ParallelAnimation {
            id: appear
            NumberAnimation { target: box; property: "opacity"; from: 0; to: 1; duration: Theme.hoverMs; easing.type: Easing.OutCubic }
            NumberAnimation { target: slide; property: "y"; from: -8; to: 0; duration: Theme.openMs; easing.type: Easing.OutCubic }
        }

        HoverHandler { id: over }
        // empty space: a card gets pinned
        MouseArea { anchors.fill: parent; onClicked: win.pin() }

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
            // takes the focus off a field
            Item { id: idle }
            Item {
                id: body
                anchors { fill: parent; margins: win.padding }
            }
        }

        // on top of everything, so it sees every press and lets it through: the mouse hides the focus
        // ring, saves and leaves a field that was not pressed, and closes the lists
        Item {
            anchors.fill: parent
            z: 100
            PointHandler {
                id: press
                onActiveChanged: {
                    if (!active) return
                    BarAnchor.keyboard = false
                    const inside = i => i.contains(i.mapFromItem(null, press.point.scenePosition.x, press.point.scenePosition.y))
                    const f = keys.Window.activeFocusItem
                    if (f && f.editorField && !inside(f.editorField)) idle.forceActiveFocus()
                    for (const d of win.dropdowns.slice()) if (!inside(d)) d.close()
                }
            }
        }
    }
}
