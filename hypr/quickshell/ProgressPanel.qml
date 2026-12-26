import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Progress of builds, downloads and other long tasks under the bar (SUPER+P, or the bar item
// that shows while there are tasks). Tasks come from `hypr-progress`; see ProgressState.qml.
Scope {
    IpcHandler {
        target: "progress"
        function toggle(): void { ProgressState.panelOpen = !ProgressState.panelOpen }
    }

    // clicking anywhere else closes the panel
    HyprlandFocusGrab {
        windows: [win]
        active: ProgressState.panelOpen
        onCleared: ProgressState.panelOpen = false
    }

    PanelWindow {
        id: win
        visible: ProgressState.panelOpen
        anchors { top: true; left: BarAnchor.has("progress"); right: !BarAnchor.has("progress") }
        margins { top: Theme.barHeight + 4; right: 6; left: BarAnchor.left("progress", implicitWidth, win.screen ? win.screen.width : 1280) }
        implicitWidth: 400
        implicitHeight: Math.min(520, 52 + Math.max(1, ProgressState.tasks.length) * 66)
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        onVisibleChanged: if (visible) { ProgressState.reload(); keys.forceActiveFocus() }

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
                Keys.onEscapePressed: ProgressState.panelOpen = false

                ColumnLayout {
                    anchors { fill: parent; margins: 12 }
                    spacing: 6

                    RowLayout {
                        Layout.fillWidth: true
                        Label { text: "Progress"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                        Label { visible: ProgressState.activeCount > 0; color: Theme.dim; text: ProgressState.activeCount + " running" }
                    }

                    Label {
                        visible: ProgressState.tasks.length === 0
                        text: "no tasks"
                        color: Theme.dim
                    }

                    ListView {
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        clip: true
                        spacing: 6
                        boundsBehavior: Flickable.StopAtBounds
                        model: ProgressState.tasks
                        delegate: Rectangle {
                            id: card
                            required property var modelData
                            readonly property bool indeterminate: modelData.pct === null || modelData.pct === undefined
                            readonly property color tone: modelData.state === "done" ? "#a3be8c" : modelData.state === "failed" ? "#bf616a" : Theme.accent
                            width: ListView.view.width
                            height: 60
                            color: "#343b49"

                            ColumnLayout {
                                anchors { fill: parent; margins: 8 }
                                spacing: 4

                                RowLayout {
                                    Layout.fillWidth: true
                                    Label { text: card.modelData.title; font.bold: true; Layout.fillWidth: true }
                                    Label {
                                        text: card.modelData.state === "failed" ? "failed" : card.indeterminate ? "" : Math.floor(card.modelData.pct) + "%"
                                        color: card.tone
                                    }
                                    Label {
                                        text: "×"
                                        color: xm.containsMouse ? Theme.bright : Theme.dim
                                        MouseArea { id: xm; anchors.fill: parent; anchors.margins: -4; hoverEnabled: true; onClicked: ProgressState.remove(card.modelData.id) }
                                    }
                                }

                                // fill bar; without a percentage a block slides along it
                                Rectangle {
                                    Layout.fillWidth: true
                                    height: 6
                                    color: Theme.bgAlt
                                    clip: true
                                    Rectangle {
                                        visible: !card.indeterminate
                                        height: parent.height
                                        width: card.indeterminate ? 0 : parent.width * Math.min(100, card.modelData.pct) / 100
                                        color: card.tone
                                    }
                                    Rectangle {
                                        id: block
                                        visible: card.indeterminate
                                        height: parent.height
                                        width: parent.width / 4
                                        color: card.tone
                                        SequentialAnimation on x {
                                            running: card.indeterminate && win.visible
                                            loops: Animation.Infinite
                                            NumberAnimation { from: -block.width; to: block.parent.width; duration: 1400 }
                                        }
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    Label {
                                        Layout.fillWidth: true
                                        color: Theme.dim
                                        font.pixelSize: Theme.fontSize - 1
                                        text: {
                                            const t = card.modelData
                                            if (t.state === "failed" && t.note) return t.note
                                            const p = []
                                            const a = ProgressState.amount(t)
                                            if (a) p.push(a)
                                            const r = ProgressState.rate(t)
                                            if (r) p.push(r)
                                            if (t.note) p.push(t.note)
                                            return p.join("  ·  ")
                                        }
                                    }
                                    Label {
                                        color: Theme.dim
                                        font.pixelSize: Theme.fontSize - 1
                                        text: {
                                            const t = card.modelData
                                            if (t.state !== "running") return ProgressState.dur(ProgressState.elapsed(t))
                                            const e = ProgressState.eta(t)
                                            return (e >= 0 ? "eta " + ProgressState.dur(e) + "  ·  " : "") + ProgressState.dur(ProgressState.elapsed(t))
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
