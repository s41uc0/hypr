import QtQuick
import ".."

// A row of a list: icon, name, state on the right. Click, Enter or Space. `action` names a second
// thing to do with it ("forget"): shown while hovered or focused, also Delete or a right click. With
// `confirm` the first of those only arms it (a red "forget?") and one half a second later does it.
// Children are put at the right end (a switch).
Rectangle {
    id: row
    property string text: ""
    property string detail: ""
    property string icon: ""            // an Icons path
    property color iconColor: lit ? Theme.live : Theme.dim
    property color textColor: heading ? Theme.dim : lit ? Theme.bright : Theme.text
    property color detailColor: hot ? Theme.text : Theme.dim
    property bool lit: false            // connected, chosen
    property bool heading: false
    property int indent: 16
    property int endPad: Theme.l    // room right of what is at the end
    property string action: ""
    property bool confirm: false
    property bool armed: false
    default property alias trailing: trail.data
    readonly property bool hot: !heading && (hover.hovered || Nav.ringed(row))
    signal clicked()
    signal secondary()

    function act() {
        if (confirm && !armed) { armed = true; guard.restart(); expire.restart() }
        else if (!guard.running) { armed = false; secondary() }
    }
    Timer { id: guard; interval: 500 }
    Timer { id: expire; interval: 3000; onTriggered: row.armed = false }
    // a list by index can put something else in this row
    onTextChanged: armed = false
    onActionChanged: armed = false
    onActiveFocusChanged: if (!activeFocus) armed = false

    implicitWidth: 260
    implicitHeight: heading ? 26 : Theme.control
    opacity: enabled ? 1 : 0.45
    color: hot ? Theme.raised : "transparent"
    Behavior on color { ColorAnimation { duration: Theme.hoverMs } }
    activeFocusOnTab: !heading
    Keys.onPressed: e => {
        if (Nav.activate(e)) { row.armed = false; if (!e.isAutoRepeat) row.clicked(); e.accepted = true }
        else if (e.key === Qt.Key_Delete && row.action !== "") { if (!e.isAutoRepeat) row.act(); e.accepted = true }
    }
    HoverHandler { id: hover; onHoveredChanged: if (!hovered) row.armed = false }
    MouseArea {
        anchors.fill: parent
        enabled: !row.heading
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onPressed: row.forceActiveFocus()
        onClicked: m => {
            if (m.button === Qt.RightButton) { if (row.action !== "") row.act() }
            else { row.armed = false; row.clicked() }
        }
    }
    Icon {
        id: mark
        visible: row.icon !== ""
        anchors { left: parent.left; leftMargin: row.indent; verticalCenter: parent.verticalCenter }
        path: row.icon
        color: row.iconColor
    }
    Text {
        anchors {
            left: mark.visible ? mark.right : parent.left; leftMargin: mark.visible ? Theme.m : row.indent
            right: end.left; rightMargin: Theme.m; verticalCenter: parent.verticalCenter
        }
        text: row.text
        elide: Text.ElideRight
        color: row.textColor
        font.family: Theme.font
        font.pixelSize: row.heading ? Theme.fontSmall : Theme.fontSize
        font.bold: row.lit
    }
    Row {
        id: end
        anchors { right: parent.right; rightMargin: row.endPad; verticalCenter: parent.verticalCenter }
        spacing: Theme.m
        Text {
            visible: row.detail !== ""
            anchors.verticalCenter: parent.verticalCenter
            text: row.detail
            color: row.detailColor
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
        }
        Rectangle {
            visible: (row.hot || row.armed) && row.action !== ""
            anchors.verticalCenter: parent.verticalCenter
            width: verb.implicitWidth + 2 * Theme.s
            height: 24
            color: row.armed ? Theme.bad : am.containsMouse ? Theme.raisedHover : "transparent"
            Text { id: verb; anchors.centerIn: parent; text: row.armed ? row.action + "?" : row.action; color: row.armed ? Theme.accentInk : Theme.text; font.family: Theme.font; font.pixelSize: Theme.fontSmall; font.underline: !row.armed }
            MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onPressed: row.forceActiveFocus(); onClicked: row.act() }
        }
        Row { id: trail; anchors.verticalCenter: parent.verticalCenter; spacing: Theme.s }
    }
    FocusRing {}
}
