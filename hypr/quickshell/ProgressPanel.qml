import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Progress of builds, downloads and other long tasks under the bar (SUPER+P, or the bar item
// that shows while there are tasks). Tasks come from `hypr-progress`; see ProgressState.qml.
Scope {
    IpcHandler {
        target: "progress"
        function toggle(): void { ProgressState.panelOpen = !ProgressState.panelOpen }
    }

    Panel {
        id: win
        anchorName: "progress"
        open: ProgressState.panelOpen
        onDismissed: ProgressState.panelOpen = false
        onOpened: ProgressState.reload()
        implicitWidth: 400
        implicitHeight: Math.min(520, col.implicitHeight + 2 * padding)

        Flickable {
            anchors.fill: parent
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            ColumnLayout {
                id: col
                width: parent.width
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    PanelLabel { text: "Progress"; color: Theme.accent; font.bold: true; Layout.fillWidth: true }
                    PanelLabel { visible: ProgressState.activeCount > 0; color: Theme.dim; text: ProgressState.activeCount + " running" }
                }

                PanelLabel {
                    visible: ProgressState.tasks.length === 0
                    text: "no tasks"
                    color: Theme.dim
                }

                // by index, so an update keeps the cards (and the keyboard focus)
                Repeater {
                    model: ProgressState.tasks.length
                    delegate: Rectangle {
                        id: card
                        required property int index
                        readonly property var modelData: ProgressState.tasks[index] || ({ id: "", title: "", pct: null, state: "" })
                        readonly property bool indeterminate: modelData.pct === null || modelData.pct === undefined
                        readonly property color tone: modelData.state === "done" ? Theme.green : modelData.state === "failed" ? Theme.red : Theme.accent
                        Layout.fillWidth: true
                        implicitHeight: 60
                        color: Theme.card

                        ColumnLayout {
                            anchors { fill: parent; margins: 8 }
                            spacing: 4

                            RowLayout {
                                Layout.fillWidth: true
                                PanelLabel { text: card.modelData.title; font.bold: true; Layout.fillWidth: true }
                                PanelLabel {
                                    text: card.modelData.state === "failed" ? "failed" : card.indeterminate ? "" : Math.floor(card.modelData.pct) + "%"
                                    color: card.tone
                                }
                                PanelButton {
                                    text: "×"
                                    tone: Theme.dim
                                    color: "transparent"
                                    implicitWidth: 20
                                    implicitHeight: 18
                                    onClicked: ProgressState.remove(card.modelData.id)
                                    onSecondary: ProgressState.remove(card.modelData.id)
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
                                PanelLabel {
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
                                PanelLabel {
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
