import QtQuick
import QtQuick.Layouts

// A row of a list in a panel: click, Enter or Space. `action` names a second thing to do with the
// row ("forget"): it shows while the row is hovered or focused, and is also Delete or a right click.
Rectangle {
    id: row
    property alias text: l.text
    property string detail: ""
    property string action: ""
    property string icon: ""        // a StatIcon kind
    property real level: 1
    property bool lit: false
    property bool heading: false
    signal clicked()
    signal secondary()
    Layout.fillWidth: true
    implicitHeight: heading ? 22 : 28
    readonly property bool hot: !heading && (hover.hovered || (activeFocus && BarAnchor.keyboard))
    color: hot ? Theme.bgAlt : "transparent"
    border.color: activeFocus && BarAnchor.keyboard ? Theme.accent : "transparent"
    border.width: 1
    activeFocusOnTab: !heading
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { row.clicked(); e.accepted = true }
        else if (e.key === Qt.Key_Delete && row.action !== "") { row.secondary(); e.accepted = true }
    }
    HoverHandler { id: hover }
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => {
            if (row.heading) return
            if (mouse.button === Qt.RightButton) { if (row.action !== "") row.secondary() }
            else row.clicked()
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
            visible: row.hot && row.action !== ""
            implicitWidth: a.implicitWidth + 12
            implicitHeight: 20
            color: am.containsMouse ? Theme.line : "transparent"
            PanelLabel { id: a; anchors.centerIn: parent; text: row.action; color: Theme.accent; font.pixelSize: Theme.fontSize - 2 }
            MouseArea { id: am; anchors.fill: parent; hoverEnabled: true; onClicked: row.secondary() }
        }
    }
}
