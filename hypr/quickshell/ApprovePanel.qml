import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// The card for Claude Code permission requests, top right on the focused screen. It appears without
// taking the keyboard; SUPER+] approves, SUPER+[ denies, and after that it holds the keyboard while
// more are waiting. In auto-approve mode (SUPER+SHIFT+]) a status card replaces it, which cannot be
// closed; hovering a line shows the whole command.
Scope {
    id: root
    readonly property var screenNow: Quickshell.screens.find(s => Hyprland.focusedMonitor && s.name === Hyprland.focusedMonitor.name) ?? Quickshell.screens[0]

    IpcHandler {
        target: "approve"
        function accept(): void { ApproveState.answer("allow") }
        function deny(): void { ApproveState.answer("deny") }
        function toggleAuto(): void { ApproveState.setAuto(!ApproveState.auto) }
        function setAuto(on: bool): void { ApproveState.setAuto(on) }
        function refresh(): void { ApproveState.reload() }
        function state(): string {
            return JSON.stringify({ auto: ApproveState.auto, focused: ApproveState.focused, waiting: ApproveState.requests.length,
                                    shown: ApproveState.current ? ApproveState.current.line : "" })
        }
    }

    Binding {
        target: ApproveState
        property: "cardHeight"
        value: card.visible ? card.implicitHeight + 8 : autoCard.visible ? autoCard.implicitHeight + 8 : 0
    }

    component Label: Text {
        color: Theme.text
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        elide: Text.ElideRight
        textFormat: Text.PlainText
    }

    component Button: Rectangle {
        property alias text: l.text
        property color tone: Theme.accent
        signal clicked
        implicitWidth: l.implicitWidth + 28
        implicitHeight: 28
        color: m.containsMouse ? tone : Theme.bgAlt
        Label { id: l; anchors.centerIn: parent; color: m.containsMouse ? Theme.bg : parent.tone }
        MouseArea { id: m; anchors.fill: parent; hoverEnabled: true; onClicked: parent.clicked() }
    }

    HyprlandFocusGrab {
        windows: [card]
        active: ApproveState.focused && card.visible
        onCleared: ApproveState.focused = false
    }

    PanelWindow {
        id: card
        readonly property var req: ApproveState.current
        visible: !ApproveState.auto && req !== null
        screen: root.screenNow
        anchors { top: true; right: true }
        margins { top: Theme.barHeight + 8; right: 12 }
        implicitWidth: 560
        implicitHeight: col.implicitHeight + 24
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hypr-approve"
        WlrLayershell.keyboardFocus: ApproveState.focused ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.None

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: ApproveState.focused ? Theme.accent : Theme.line
            border.width: ApproveState.focused ? 2 : 1

            FocusScope {
                id: keys
                anchors.fill: parent
                focus: true
                Keys.onPressed: e => {
                    if (!ApproveState.focused) return
                    e.accepted = true
                    if (e.key === Qt.Key_Escape) ApproveState.focused = false
                    else if ((e.key === Qt.Key_Return || e.key === Qt.Key_Enter) && !e.isAutoRepeat) ApproveState.answer("allow")
                    else if (e.key === Qt.Key_Delete && !e.isAutoRepeat) ApproveState.answer("deny")
                    else if (e.key === Qt.Key_Up) ApproveState.move(-1)
                    else if (e.key === Qt.Key_Down) ApproveState.move(1)
                    else if (e.key === Qt.Key_PageUp) body.scroll(-1)
                    else if (e.key === Qt.Key_PageDown) body.scroll(1)
                }

                ColumnLayout {
                    id: col
                    anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                    spacing: 8

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Label {
                            Layout.fillWidth: true
                            color: Theme.bright
                            font.bold: true
                            text: card.req ? card.req.project + (card.req.title ? "  ·  " + card.req.title : "") : ""
                        }
                        Label {
                            visible: ApproveState.requests.length > 1
                            color: Theme.accent
                            text: (ApproveState.index + 1) + " / " + ApproveState.requests.length
                        }
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 10
                        Label { color: Theme.accent; text: card.req ? card.req.tool : "" }
                        Label {
                            Layout.fillWidth: true
                            color: Theme.dim
                            text: {
                                const r = card.req
                                if (!r) return ""
                                return [r.agent ? "subagent " + r.agentType : "", r.workspace ? "workspace " + r.workspace : "", r.cwd]
                                    .filter(x => x).join("  ·  ")
                            }
                            elide: Text.ElideMiddle
                        }
                    }

                    Label {
                        visible: text !== ""
                        Layout.fillWidth: true
                        color: "#ebcb8b"
                        wrapMode: Text.Wrap
                        text: card.req ? card.req.warn.join("  ·  ") : ""
                    }

                    // the whole command or change; scrolls when it does not fit
                    Rectangle {
                        Layout.fillWidth: true
                        Layout.preferredHeight: Math.min(320, detail.implicitHeight + 16)
                        color: Theme.bgAlt

                        Flickable {
                            id: body
                            anchors { fill: parent; margins: 8 }
                            clip: true
                            contentWidth: width
                            contentHeight: detail.implicitHeight
                            boundsBehavior: Flickable.StopAtBounds
                            readonly property int hidden: Math.max(0, Math.ceil((contentHeight - height - contentY) / (detail.implicitHeight / Math.max(1, detail.lineCount))))
                            function scroll(pages) { contentY = Math.max(0, Math.min(contentHeight - height, contentY + pages * (height - 20))) }
                            Connections { target: ApproveState; function onCurrentIdChanged() { body.contentY = 0 } }

                            TextEdit {
                                id: detail
                                width: body.width
                                readOnly: true
                                activeFocusOnPress: false
                                textFormat: TextEdit.PlainText
                                wrapMode: TextEdit.WrapAnywhere
                                color: Theme.bright
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                                text: card.req ? card.req.detail : ""
                            }
                        }
                    }

                    Label {
                        visible: body.hidden > 0
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        color: "#ebcb8b"
                        font.bold: true
                        text: "▼ " + body.hidden + " more lines ▼"
                    }

                    Label {
                        visible: text !== ""
                        Layout.fillWidth: true
                        color: Theme.dim
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        text: card.req ? card.req.note : ""
                    }

                    // the others waiting, a few around the one shown
                    ColumnLayout {
                        Layout.fillWidth: true
                        visible: ApproveState.requests.length > 1
                        spacing: 2
                        Repeater {
                            model: {
                                const first = Math.max(0, Math.min(ApproveState.index - 2, ApproveState.requests.length - 5))
                                return ApproveState.requests.slice(first, first + 5)
                            }
                            delegate: Rectangle {
                                id: other
                                required property var modelData
                                Layout.fillWidth: true
                                implicitHeight: 20
                                color: modelData.id === ApproveState.currentId ? Theme.line : "transparent"
                                Label {
                                    anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                    verticalAlignment: Text.AlignVCenter
                                    font.pixelSize: Theme.fontSize - 1
                                    text: other.modelData.project + "  ·  " + other.modelData.tool + "  " + other.modelData.line
                                }
                                MouseArea { anchors.fill: parent; onClicked: ApproveState.selected = other.modelData.id }
                            }
                        }
                    }

                    RowLayout {
                        Layout.alignment: Qt.AlignRight
                        spacing: 8
                        Button { text: "Deny"; tone: "#bf616a"; onClicked: ApproveState.answer("deny") }
                        Button { text: "Approve"; tone: "#a3be8c"; onClicked: ApproveState.answer("allow") }
                    }
                }
            }
        }
    }

    // auto-approve: stays until the mode is off and never takes the keyboard
    PanelWindow {
        id: autoCard
        visible: ApproveState.auto
        screen: root.screenNow
        anchors { top: true; right: true }
        margins { top: Theme.barHeight + 8; right: 12 }
        implicitWidth: 460
        implicitHeight: autoCol.implicitHeight + 20
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.namespace: "hypr-approve-auto"
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
        // the lines stand still while the pointer is on the card, so the one being read stays put
        property var held: []
        readonly property var lines: cardHover.hovered ? held : ApproveState.status

        Rectangle {
            HoverHandler { id: cardHover; onHoveredChanged: if (hovered) autoCard.held = ApproveState.status }
            anchors.fill: parent
            color: Theme.bg
            border.color: "#bf616a"
            border.width: 2

            ColumnLayout {
                id: autoCol
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10 }
                spacing: 6

                Label { text: "Auto-approving everything"; color: "#bf616a"; font.bold: true }

                // by index: the list is read again twice a second, and the hovered line must survive that
                Repeater {
                    model: Math.min(10, autoCard.lines.length)
                    delegate: ColumnLayout {
                        id: line
                        required property int index
                        readonly property var modelData: autoCard.lines[index] ?? ({ project: "", title: "", state: "", time: 0, tool: "", line: "", detail: "" })
                        HoverHandler { id: lineHover }
                        readonly property bool busy: modelData.state === "running"
                        readonly property int age: Math.max(0, ApproveState.now - modelData.time)
                        Layout.fillWidth: true
                        spacing: 0
                        RowLayout {
                            Layout.fillWidth: true
                            Label {
                                Layout.fillWidth: true
                                color: Theme.dim
                                font.pixelSize: Theme.fontSize - 1
                                text: line.modelData.project + (line.modelData.title ? "  ·  " + line.modelData.title : "")
                            }
                            Label {
                                color: line.busy ? "#a3be8c" : Theme.dim
                                font.pixelSize: Theme.fontSize - 1
                                text: line.modelData.state + "  " + (line.age < 60 ? line.age + "s" : Math.floor(line.age / 60) + "m")
                            }
                        }
                        Label {
                            visible: !lineHover.hovered
                            Layout.fillWidth: true
                            color: line.busy ? Theme.bright : Theme.text
                            text: line.modelData.tool + "  " + line.modelData.line
                        }
                        // the whole of it; the wheel scrolls what does not fit
                        Flickable {
                            visible: lineHover.hovered
                            Layout.fillWidth: true
                            Layout.preferredHeight: Math.min(260, full.implicitHeight)
                            contentHeight: full.implicitHeight
                            clip: true
                            boundsBehavior: Flickable.StopAtBounds
                            Label {
                                id: full
                                width: parent.width
                                wrapMode: Text.WrapAnywhere
                                elide: Text.ElideNone
                                color: Theme.bright
                                text: line.modelData.tool + "  " + (line.modelData.detail || line.modelData.line)
                            }
                        }
                    }
                }

                Label {
                    visible: autoCard.lines.length > 10
                    color: Theme.dim
                    text: "+ " + (autoCard.lines.length - 10) + " more"
                }
            }
        }
    }
}
