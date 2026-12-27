import QtQuick

// A button in a panel: click, Enter or Space. Delete or a right click is `secondary`.
// `lit` marks what is on or chosen; `enabled: false` dims it.
Rectangle {
    id: btn
    property alias text: t.text
    property bool lit: false
    property color tone: Theme.text
    property int fontSize: Theme.fontSize
    signal clicked()
    signal secondary()
    implicitWidth: Math.max(24, t.implicitWidth + 16)
    implicitHeight: 24
    opacity: enabled ? 1 : 0.35
    color: lit && enabled ? Theme.accent : (m.containsMouse ? Theme.line : Theme.bgAlt)
    border.color: activeFocus && BarAnchor.keyboard ? Theme.bright : "transparent"
    border.width: 1
    activeFocusOnTab: true
    Keys.onPressed: e => {
        if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) { btn.clicked(); e.accepted = true }
        else if (e.key === Qt.Key_Delete) { btn.secondary(); e.accepted = true }
    }
    PanelLabel {
        id: t
        anchors.centerIn: parent
        width: Math.min(implicitWidth, parent.width - 8)
        horizontalAlignment: Text.AlignHCenter
        font.pixelSize: btn.fontSize
        color: btn.lit && btn.enabled ? Theme.bg : btn.tone
    }
    MouseArea {
        id: m
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        onClicked: mouse => mouse.button === Qt.RightButton ? btn.secondary() : btn.clicked()
    }
}
