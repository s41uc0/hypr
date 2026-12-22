import Quickshell
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// Month calendar under the bar (click the time): Monday first, ISO week numbers in the left column.
Scope {
    HyprlandFocusGrab {
        windows: [win]
        active: CalendarState.open
        onCleared: CalendarState.open = false
    }

    PanelWindow {
        id: win
        visible: CalendarState.open
        anchors { top: true }
        margins { top: Theme.barHeight + 4 }
        implicitWidth: 300
        implicitHeight: col.implicitHeight + 24
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        property int offset: 0      // months from the current one
        onVisibleChanged: if (visible) offset = 0

        readonly property date today: new Date()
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

        Keys.onEscapePressed: CalendarState.open = false

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            radius: 6

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Text {
                        text: "‹"; color: Theme.accent; font.pixelSize: 18; font.family: Theme.font
                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: win.offset-- }
                    }
                    Text {
                        Layout.fillWidth: true
                        horizontalAlignment: Text.AlignHCenter
                        text: Qt.formatDate(win.first, "MMMM yyyy")
                        color: Theme.bright; font.bold: true; font.family: Theme.font; font.pixelSize: Theme.fontSize
                        MouseArea { anchors.fill: parent; onClicked: win.offset = 0 }
                    }
                    Text {
                        text: "›"; color: Theme.accent; font.pixelSize: 18; font.family: Theme.font
                        MouseArea { anchors.fill: parent; anchors.margins: -6; onClicked: win.offset++ }
                    }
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
                            radius: 4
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
}
