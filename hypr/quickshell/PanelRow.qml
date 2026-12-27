import QtQuick
import QtQuick.Layouts

// A row of a list in a panel: click, Enter or Space. `action` names a second thing to do with the
// row ("forget"): it shows while the row is hovered or focused, and is also Delete or a right click.
// With `confirm` the first of those only arms it (a red "forget?") and a later one does it.
Rectangle {
    id: row
    property alias text: l.text
    property string detail: ""
    property string action: ""
    property bool confirm: false    // the action destroys something: ask first
    property bool armed: false
    property string icon: ""        // a StatIcon kind
    property real level: 1
    property bool lit: false
    property bool heading: false
    signal clicked()
    signal secondary()
    // the button, a right click and Delete all come through here
    function act() {
        if (confirm && !armed) { armed = true; guard.restart(); expire.restart() }
        else if (!guard.running) { armed = false; secondary() }
    }
    // a double click must not confirm
    Timer { id: guard; interval: 500 }
    Timer { id: expire; interval: 3000; onTriggered: row.armed = false }
    // a list by index can put something else in this row
    onTextChanged: armed = false
    onActionChanged: armed = false
    onActiveFocusChanged: if (!activeFocus) armed = false
    Layout.fillWidth: true
    implicitHeight: heading ? 22 : 28
    readonly property bool hot: !heading && (hover.hovered || (activeFocus && BarAnchor.keyboard))
    color: hot ? Theme.bgAlt : "transparent"
    border.color: activeFocus && BarAnchor.keyboard ? Theme.accent : "transparent"
    border.width: 1
    activeFocusOnTab: !heading
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { row.armed = false; row.clicked(); e.accepted = true }
        // a held key repeats past the guard
        else if (e.key === Qt.Key_Delete && row.action !== "") { if (!e.isAutoRepeat) row.act(); e.accepted = true }
    }
    HoverHandler { id: hover; onHoveredChanged: if (!hovered) row.armed = false }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (row.heading) return
            if (mouse.button === Qt.RightButton) { if (row.action !== "") row.act() }
            else { row.armed = false; row.clicked() }
        }
    }
    RowLayout {
        anchors { fill: parent; leftMargin: 6; rightMargin: 4 }
        spacing: 8
        StatIcon { visible: row.icon !== ""; kind: row.icon; level: row.level; color: row.lit ? Theme.bright : Theme.dim }
        PanelLabel {
            id: l
            Layout.fillWidth: true
            color: row.heading ? Theme.dim : (row.lit ? Theme.bright : Theme.text)
            font.bold: row.lit
            font.pixelSize: row.heading ? Theme.fontSize - 2 : Theme.fontSize
        }
        PanelLabel { visible: row.detail !== ""; text: row.detail; color: Theme.dim }
        Rectangle {
            visible: (row.hot || row.armed) && row.action !== ""
            implicitWidth: a.implicitWidth + 12
            implicitHeight: 20
            color: am.containsMouse ? Theme.line : "transparent"
            PanelLabel { id: a; anchors.centerIn: parent; text: row.armed ? row.action + "?" : row.action; color: row.armed ? Theme.red : Theme.accent; font.pixelSize: Theme.fontSize - 2 }
            MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: row.act() }
        }
    }
}
