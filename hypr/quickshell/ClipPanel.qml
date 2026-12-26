import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Clipboard history under the bar (click the clipboard icon): click an entry to copy it again.
Scope {
    IpcHandler {
        target: "clip"
        function toggle(): void { ClipState.panelOpen = !ClipState.panelOpen }
    }

    // clicking anywhere else closes the panel
    HyprlandFocusGrab {
        windows: [win]
        active: ClipState.panelOpen
        onCleared: ClipState.panelOpen = false
    }

    PanelWindow {
        id: win
        visible: ClipState.panelOpen
        anchors { top: true; left: BarAnchor.has("clip"); right: !BarAnchor.has("clip") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("clip", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 380
        implicitHeight: 420
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible) { list.currentIndex = 0; list.forceActiveFocus() }   // arrows pick an entry, Enter copies it

        component Label: Text {
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            elide: Text.ElideRight
        }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            FocusScope {
                id: keys
                anchors.fill: parent
                Keys.onEscapePressed: ClipState.panelOpen = false

                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: "Clipboard"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                        Rectangle {
                            implicitWidth: ct.implicitWidth + 16
                            implicitHeight: 24
                            color: cm.containsMouse ? Theme.line : Theme.bgAlt
                            Label { id: ct; anchors.centerIn: parent; text: "clear" }
                            MouseArea { id: cm; anchors.fill: parent; hoverEnabled: true; onClicked: ClipState.clear() }
                        }
                    }

                    Label {
                        visible: ClipState.items.length === 0
                        text: "nothing copied yet"
                        color: Theme.dim
                    }

                    ListView {
                        id: list
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 2
                        boundsBehavior: Flickable.StopAtBounds
                        model: ClipState.items
                        keyNavigationEnabled: true
                        function pickCurrent() {
                            if (currentIndex < 0 || currentIndex >= ClipState.items.length) return
                            ClipState.copy(ClipState.items[currentIndex])
                            ClipState.panelOpen = false
                        }
                        Keys.onReturnPressed: pickCurrent()
                        Keys.onEnterPressed: pickCurrent()
                        Keys.onSpacePressed: pickCurrent()
                        Keys.onPressed: e => { if (e.key === Qt.Key_Delete && (e.modifiers & Qt.ShiftModifier)) { ClipState.clear(); e.accepted = true } }
                        delegate: Rectangle {
                            id: row
                            required property string modelData
                            width: ListView.view.width
                            height: 28
                            color: m.containsMouse || (ListView.isCurrentItem && ListView.view.activeFocus) ? Theme.bgAlt : "transparent"
                            Label {
                                anchors { fill: parent; leftMargin: 6; rightMargin: 6 }
                                verticalAlignment: Text.AlignVCenter
                                text: row.modelData.replace(/\s+/g, " ").trim()
                            }
                            MouseArea {
                                id: m
                                anchors.fill: parent
                                hoverEnabled: true
                                onClicked: { ClipState.copy(row.modelData); ClipState.panelOpen = false }
                            }
                        }
                    }
                }
            }
        }
    }
}
