import Quickshell.Services.Notifications
import QtQuick
import QtQuick.Layouts
import "controls"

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

    readonly property bool critical: notif.urgency === NotificationUrgency.Critical

    implicitHeight: col.implicitHeight + 2 * Theme.l
    color: hover.hovered ? Qt.lighter(Theme.bgAlt, 1.08) : Theme.bgAlt
    border.color: current ? Theme.accent : critical ? Theme.bad : popup ? Theme.accent : Theme.line
    border.width: current || critical ? 2 : 1

    // critical: a bar down the left side too, so it is not only the colour
    Rectangle {
        visible: card.critical
        width: Theme.xs
        height: parent.height
        color: Theme.bad
    }
    HoverHandler { id: hover }
    MouseArea {
        anchors.fill: parent
        onClicked: card.opened()
    }

    IconBtn {
        anchors { top: parent.top; right: parent.right; margins: Theme.s }
        icon: Icons.close
        iconSize: 13
        onClicked: card.notif.dismiss()
    }

    ColumnLayout {
        id: col
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.l }
        spacing: Theme.s

        Text {
            Layout.fillWidth: true
            Layout.rightMargin: Theme.xl
            text: card.plain(card.notif.summary)
            textFormat: Text.PlainText
            color: Theme.bright
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            font.bold: true
            elide: Text.ElideRight
        }
        Text {
            Layout.fillWidth: true
            visible: text !== ""
            text: card.plain(card.notif.body)
            textFormat: Text.PlainText
            color: Theme.text
            font.family: Theme.font
            font.pixelSize: Theme.fontSize
            wrapMode: Text.Wrap
            maximumLineCount: card.expanded ? 1000 : (card.popup ? 3 : 4)
            elide: Text.ElideRight
            onTruncatedChanged: if (truncated) card.canExpand = true
        }
        // show more / less
        IconBtn {
            visible: card.canExpand
            Layout.alignment: Qt.AlignHCenter
            icon: card.expanded ? Icons.chevronUp : Icons.chevronDown
            iconSize: 12
            implicitWidth: Theme.xxl
            implicitHeight: Theme.xl
            onClicked: card.expanded = !card.expanded
        }
        Flow {
            Layout.fillWidth: true
            visible: card.notif.actions.some(a => a.text.trim() !== "" && a.identifier !== "default")
            Layout.topMargin: Theme.xs
            spacing: Theme.s
            Repeater {
                model: card.notif.actions
                delegate: Btn {
                    required property var modelData
                    visible: modelData.text.trim() !== "" && modelData.identifier !== "default"
                    width: Math.min(implicitWidth, col.width)
                    text: modelData.text
                    onClicked: { modelData.invoke(); card.closed() }
                }
            }
        }
    }
}
