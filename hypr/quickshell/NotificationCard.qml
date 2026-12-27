import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts

// One notification: summary, body, clickable action buttons, a close button.
Rectangle {
    id: card
    required property var notif
    property bool current: false   // picked with the keyboard
    property bool popup: false
    property bool expanded: false
    property bool canExpand: false   // set once the body has been truncated
    signal opened()   // the card itself was clicked
    signal closed()   // one of its action buttons was

    // markdown (Claude sends it) as plain text; code is set aside first so nothing inside it is touched
    function plain(text) {
        const code = []
        const keep = c => "\u0001" + (code.push(c) - 1) + "\u0001"
        return (text || "")
            .replace(/^[ \t]*```[^\n]*\n([\s\S]*?)(?:^[ \t]*```[ \t]*$\n?|(?![\s\S]))/gm, (m, c) => keep(c))
            .replace(/`([^`\n]+)`/g, (m, c) => keep(c))
            .replace(/^[ \t]*#{1,6}[ \t]+/gm, "")
            .replace(/!?\[([^\]\n]*)\]\((?:[^()\n]|\([^()\n]*\))*\)/g, "$1")
            // table: drop the |---|---| line, put dots between the cells of the others
            .replace(/^[ \t]*\|?[ \t:]*-{3,}[-| \t:]*\|[-| \t:]*(\n|$)/gm, "")
            .replace(/^[ \t]*\|(.*?)\|?[ \t]*$/gm, (m, row) => row.split("|").map(c => c.trim()).join("  ·  "))
            // emphasis only around whole words: a*b, *.txt, file_names_here and __init__ stay
            .replace(/(^|[^\w*])\*\*(?!\s)([^\n]*?[^\s*])\*\*(?![\w*])/gm, "$1$2")
            .replace(/(^|[^\w])__(?!\s)([^_\n]*\s[^_\n]*[^\s_])__(?!\w)/gm, "$1$2")
            .replace(/(^|[^\w*])\*(?![\s*])([^*\n]*[^\s*])\*(?![\w*])/gm, "$1$2")
            .replace(/(^|[^\w])~~(?!\s)([^~\n]*[^\s~])~~/gm, "$1$2")
            .replace(/\u0001(\d+)\u0001/g, (m, i) => code[i])
            .trim()
    }

    implicitHeight: col.implicitHeight + 24
    color: Theme.bgAlt
    border.color: current ? Theme.accent : (notif.urgency === NotificationUrgency.Critical ? Theme.bright : Theme.line)
    border.width: current ? 2 : 1

    MouseArea {
        anchors.fill: parent
        onClicked: card.opened()
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
        spacing: 6

        RowLayout {
            Layout.fillWidth: true
            Text {
                Layout.fillWidth: true
                text: card.plain(card.notif.summary)
                textFormat: Text.PlainText
                color: Theme.bright
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                font.bold: true
                elide: Text.ElideRight
            }
            Text {
                text: "✕"
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                MouseArea {
                    anchors { fill: parent; margins: -6 }
                    onClicked: card.notif.dismiss()
                }
            }
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: card.plain(card.notif.body)
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            wrapMode: Text.Wrap
            maximumLineCount: card.expanded ? 1000 : (card.popup ? 3 : 4)
            elide: Text.ElideRight
            onTruncatedChanged: if (truncated) card.canExpand = true
        }
        Text {
            Layout.fillWidth: true
            visible: card.canExpand
            text: card.expanded ? "show less" : "show more"
            color: Theme.accent
            font.family: Theme.font
            font.pixelSize: Theme.fontSize - 1
            MouseArea {
                anchors { fill: parent; margins: -4 }
                onClicked: card.expanded = !card.expanded
            }
        }
        Flow {
            Layout.fillWidth: true
            visible: card.notif.actions.some(a => a.text.trim() !== "" && a.identifier !== "default")
            Layout.topMargin: 4
            spacing: 8
            Repeater {
                model: card.notif.actions
                delegate: Rectangle {
                    id: btn
                    required property var modelData
                    visible: modelData.text.trim() !== "" && modelData.identifier !== "default"
                    width: Math.max(label.implicitWidth + 28, 72)
                    height: label.implicitHeight + 12
                    radius: 4
                    color: area.pressed ? Theme.text : (area.containsMouse ? Theme.accent : Theme.line)
                    Behavior on color { ColorAnimation { duration: 100 } }
                    Text {
                        id: label
                        anchors.centerIn: parent
                        text: btn.modelData.text
                        color: area.containsMouse ? Theme.bg : Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize - 1
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        onClicked: { btn.modelData.invoke(); card.closed() }
                    }
                }
            }
        }
    }
}
