import QtQuick
import ".."

// Small and quiet until used. The first click (or Enter, Space, Delete) turns it into a red
// "Remove?", which ignores clicks for half a second; the next one is `confirmed`. It goes back after
// three seconds, or when the pointer or the focus leaves.
Rectangle {
    id: btn
    property string icon: Icons.trash
    property string text: ""            // beside the icon while quiet
    property string question: "Remove?"
    property color tone: Theme.bad
    property bool armed: false
    signal confirmed()

    function press() {
        if (!armed) { armed = true; guard.restart(); expire.restart() }
        else if (!guard.running) { armed = false; confirmed() }
    }
    Timer { id: guard; interval: 500 }
    Timer { id: expire; interval: 3000; onTriggered: btn.armed = false }
    onActiveFocusChanged: if (!activeFocus) armed = false
    onVisibleChanged: if (!visible) armed = false

    implicitWidth: armed ? ask.implicitWidth + 2 * Theme.m : btn.text !== "" ? quiet.implicitWidth + 2 * Theme.m : 28
    implicitHeight: 30
    opacity: enabled ? 1 : 0.45
    color: armed ? Theme.bad : mouse.containsMouse ? Theme.raised : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (Nav.activate(e) || e.key === Qt.Key_Delete) { if (!e.isAutoRepeat) btn.press(); e.accepted = true }
    }
    Row {
        id: quiet
        visible: !btn.armed
        anchors.centerIn: parent
        spacing: Theme.s
        Icon { path: btn.icon; color: btn.tone; anchors.verticalCenter: parent.verticalCenter }
        Text { visible: btn.text !== ""; text: btn.text; color: btn.tone; font.family: Theme.font; font.pixelSize: Theme.fontSize; anchors.verticalCenter: parent.verticalCenter }
    }
    Text {
        id: ask
        visible: btn.armed
        anchors.centerIn: parent
        text: btn.question
        color: Theme.accentInk
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        font.bold: true
    }
    FocusRing {}
    MouseArea {
        id: mouse
        anchors.fill: parent
        hoverEnabled: true
        onPressed: btn.forceActiveFocus()
        onClicked: btn.press()
        onContainsMouseChanged: if (!containsMouse) btn.armed = false
    }
}
