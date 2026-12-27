import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "controls"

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
        hoverable: true
        open: ProgressState.panelOpen
        onDismissed: ProgressState.panelOpen = false
        onPinRequested: ProgressState.panelOpen = true
        onShownChanged: if (shown) ProgressState.reload()
        padding: Theme.l
        implicitWidth: 400
        implicitHeight: Math.min(520, col.implicitHeight + 2 * padding)

        Flickable {
            anchors.fill: parent
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            // else it takes the click that pins a hover card
            interactive: contentHeight > height

            ColumnLayout {
                id: col
                width: parent.width
                spacing: Theme.s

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
                        readonly property color tone: modelData.state === "done" ? Theme.live : modelData.state === "failed" ? Theme.bad : Theme.accent
                        Layout.fillWidth: true
                        implicitHeight: inner.implicitHeight + 2 * Theme.m
                        color: Theme.bgAlt

                        ColumnLayout {
                            id: inner
                            anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.m }
                            spacing: Theme.s

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.s
                                // done and failed have a mark, not only a colour
                                Icon {
                                    visible: card.modelData.state !== "running"
                                    path: card.modelData.state === "failed" ? Icons.close : Icons.check
                                    color: card.tone
                                    size: 13
                                    stroke: 3
                                }
                                PanelLabel { text: card.modelData.title; font.bold: true; color: Theme.bright; Layout.fillWidth: true }
                                PanelLabel {
                                    text: card.modelData.state === "failed" ? "failed" : card.indeterminate ? "" : Math.floor(card.modelData.pct) + "%"
                                    color: card.tone
                                }
                                IconBtn {
                                    icon: Icons.close
                                    iconSize: 12
                                    implicitWidth: 24
                                    implicitHeight: 24
                                    onClicked: ProgressState.remove(card.modelData.id)
                                    onSecondary: ProgressState.remove(card.modelData.id)
                                }
                            }

                            // fill bar; without a percentage a block slides along it
                            Rectangle {
                                Layout.fillWidth: true
                                implicitHeight: 8
                                color: Theme.well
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
                                        running: card.indeterminate && win.shown
                                        loops: Animation.Infinite
                                        NumberAnimation { from: -block.width; to: block.parent.width; duration: 1400 }
                                    }
                                }
                            }

                            RowLayout {
                                Layout.fillWidth: true
                                spacing: Theme.m
                                PanelLabel {
                                    Layout.fillWidth: true
                                    color: Theme.dim
                                    font.pixelSize: Theme.fontSmall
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
                                    font.pixelSize: Theme.fontSmall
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
