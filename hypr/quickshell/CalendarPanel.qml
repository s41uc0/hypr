import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts

// Month calendar under the bar (click the time): Monday first, ISO week numbers in the left column.
Scope {
    IpcHandler {
        target: "calendar"
        function toggle(): void { CalendarState.open = !CalendarState.open }
    }

    Panel {
        id: win
        anchorName: "calendar"
        centered: true
        open: CalendarState.open
        onDismissed: CalendarState.open = false
        onOpened: { offset = 0; today = new Date(); month.forceActiveFocus() }
        implicitWidth: 300
        implicitHeight: col.implicitHeight + 2 * padding

        property int offset: 0      // months from the current one
        property date today: new Date()

        readonly property date first: new Date(today.getFullYear(), today.getMonth() + offset, 1)
        // Monday of the week holding the 1st
        readonly property date start: new Date(first.getFullYear(), first.getMonth(), 1 - (first.getDay() + 6) % 7)

        function isoWeek(d) {
            const t = new Date(Date.UTC(d.getFullYear(), d.getMonth(), d.getDate()))
            const day = t.getUTCDay() || 7
            t.setUTCDate(t.getUTCDate() + 4 - day)
            const y0 = new Date(Date.UTC(t.getUTCFullYear(), 0, 1))
            return Math.ceil(((t - y0) / 86400000 + 1) / 7)
        }

        ColumnLayout {
            id: col
            anchors { left: parent.left; right: parent.right; top: parent.top }
            spacing: 6

            // the arrows change the month, whichever button has the focus
            Keys.onPressed: e => {
                if (e.key === Qt.Key_Left || e.key === Qt.Key_Up || e.key === Qt.Key_PageUp) win.offset--
                else if (e.key === Qt.Key_Right || e.key === Qt.Key_Down || e.key === Qt.Key_PageDown) win.offset++
                else return
                e.accepted = true
            }

            RowLayout {
                Layout.fillWidth: true
                PanelButton { text: "‹"; tone: Theme.accent; fontSize: 18; onClicked: win.offset-- }
                PanelButton {
                    id: month
                    Layout.fillWidth: true
                    text: Qt.formatDate(win.first, "MMMM yyyy")
                    tone: Theme.bright
                    color: activeFocus && BarAnchor.keyboard ? Theme.bgAlt : "transparent"
                    onClicked: win.offset = 0
                }
                PanelButton { text: "›"; tone: Theme.accent; fontSize: 18; onClicked: win.offset++ }
            }

            GridLayout {
                columns: 8
                columnSpacing: 0
                rowSpacing: 2
                Layout.fillWidth: true

                // header row: week column title top left, then the weekdays
                Text {
                    text: "Wk"; color: Theme.dim
                    Layout.fillWidth: true; Layout.preferredWidth: 1
                    horizontalAlignment: Text.AlignHCenter
                    font.family: Theme.font; font.pixelSize: Theme.fontSize
                }
                Repeater {
                    model: ["Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"]
                    Text {
                        text: modelData; color: Theme.accent
                        Layout.fillWidth: true; Layout.preferredWidth: 1
                        horizontalAlignment: Text.AlignHCenter
                        font.family: Theme.font; font.pixelSize: Theme.fontSize
                    }
                }

                Repeater {
                    model: 48
                    Rectangle {
                        id: cell
                        readonly property int row: Math.floor(index / 8)
                        readonly property int c: index % 8
                        readonly property date d: new Date(win.start.getFullYear(), win.start.getMonth(), win.start.getDate() + row * 7 + Math.max(c - 1, 0))
                        readonly property bool weekCol: c === 0
                        readonly property bool isToday: !weekCol && d.toDateString() === win.today.toDateString()
                        readonly property bool inMonth: d.getMonth() === win.first.getMonth()
                        Layout.fillWidth: true; Layout.preferredWidth: 1
                        implicitHeight: 26
                        color: isToday ? Theme.accent : "transparent"
                        Text {
                            anchors.centerIn: parent
                            text: cell.weekCol ? win.isoWeek(new Date(cell.d.getFullYear(), cell.d.getMonth(), cell.d.getDate() + 3)) : cell.d.getDate()
                            color: cell.isToday ? Theme.bg : (cell.weekCol ? Theme.dim : (cell.inMonth ? Theme.text : Theme.line))
                            font.family: Theme.font; font.pixelSize: Theme.fontSize
                        }
                    }
                }
            }
        }
    }
}
