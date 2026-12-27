import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "controls"

// SUPER+A: ask what should change; Enter opens the tiled session where Claude works
// (hypr-ai, through ai-session.sh). Up/Down walk through earlier sessions, with their last chats and changes
// above the box; Tab there picks one of its commits and Enter reverts it; Enter otherwise reopens the session, sending it what you typed (if anything) as a new prompt. With uncommitted changes in the repository it first
// asks what to do with them. `qs ipc call ai toggle` shows/hides the box.
Scope {
    id: root
    property bool open: false

    property var sessions: [] // all of them, for the totals
    readonly property var history: sessions.filter(s => !s.live) // earlier sessions {p, id, cwd, ai, start, end, turns, files, commits}, oldest first
    property int pos: 0       // history.length = the line being typed
    property string draft: "" // the new prompt, kept while browsing
    property int sel: -1      // the commit of the old session picked with Tab
    readonly property var commit: sel < 0 ? null : old?.commits[sel] ?? null
    property var changes: []  // uncommitted files
    property int commits: 0
    readonly property int made: sessions.filter(h => h.ai).length
    readonly property int secs: sessions.reduce((n, h) => n + (h.secs || 0), 0)
    property var pending: null // ai-session.sh arguments waiting for the answer about them
    readonly property var old: pos < history.length ? history[pos] : null
    readonly property string script: Qt.resolvedUrl("ai-session.sh").toString().replace("file://", "")

    Process {
        id: list
        command: ["bash", root.script, "list"]
        stdout: StdioCollector {
            onStreamFinished: {
                const typing = root.pos === root.history.length
                root.sessions = JSON.parse(text || "[]")
                if (typing) root.pos = root.history.length
            }
        }
    }

    Process {
        id: status
        command: ["bash", root.script, "dirty"]
        stdout: StdioCollector {
            onStreamFinished: root.changes = text.split("\n").filter(l => l !== "")
        }
    }

    Process {
        id: count
        command: ["bash", root.script, "commits"]
        stdout: StdioCollector {
            onStreamFinished: root.commits = parseInt(text) || 0
        }
    }

    function recall(step: int): void {
        const next = Math.max(0, Math.min(history.length, pos + step))
        if (next === pos || pending) return
        if (pos === history.length) draft = input.text
        pos = next
        sel = -1
        input.text = next === history.length ? draft : "" // a reply belongs to the session it was typed at
    }

    function pick(): void { // the next commit that is still in, then none again
        const c = old?.commits ?? []
        let i = sel + 1
        while (i < c.length && c[i].reverted) i++
        sel = i < c.length ? i : -1
    }

    function submit(): void {
        if (pending) return answer("commit")
        if (!old && input.text === "") return
        if (commit && input.text === "") {
            if (changes.length) pending = ["revert", commit.h]
            else start(["bash", script, "revert", commit.h])
            return
        }
        // a prompt sent from this box gets hypr-ai's checks and commits, also in a session started by hand
        const ai = !old || old.ai || input.text !== ""
        const args = old ? ["resume", old.id, old.cwd, String(ai), input.text] : ["new", input.text]
        // only reopening a session started by hand: no commit rule, so there is nothing to ask
        if (changes.length && ai) pending = args
        else start(["bash", script].concat(args))
    }

    function answer(how: string): void {
        start(["bash", "-c", 'bash "$0" clean "$1" && shift && exec bash "$0" "$@"', script, how].concat(pending))
    }

    function start(command: var): void {
        Quickshell.execDetached(command)
        open = false
    }

    function when(t: string): string {
        const d = new Date(t)
        const day = d.toDateString() === new Date().toDateString() ? "today" : Qt.formatDateTime(d, "ddd d MMM")
        return day + " " + Qt.formatDateTime(d, "HH:mm")
    }

    function span(a: string, b: string): string {
        const m = Math.round((new Date(b) - new Date(a)) / 60000)
        return m < 1 ? "under a minute" : m < 60 ? m + " min" : m < 1440 ? Math.floor(m / 60) + " h " + m % 60 + " min" : Math.round(m / 1440) + " days"
    }

    Component.onCompleted: list.running = true // reading the transcripts takes a moment: the last list shows meanwhile

    IpcHandler {
        target: "ai"
        function toggle(): void { root.open = !root.open }
    }

    component Label: Text {
        color: Theme.dim
        font.family: Theme.font
        font.pixelSize: Theme.fontSize
        textFormat: Text.PlainText
        elide: Text.ElideRight
    }

    component Card: Rectangle {
        color: Theme.bg
        border.color: Theme.border
        border.width: 1
    }

    // the buttons are for the mouse: the keyboard stays in the box, which has a key for each
    component BoxBtn: Btn {
        activeFocusOnTab: false
        onClicked: input.forceActiveFocus()
    }

    PanelWindow {
        visible: root.open
        implicitWidth: 760
        implicitHeight: 64 + 2 * 364 // room above the box for the card; the same below keeps the box centred
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        // the preview of an earlier session, or the question about uncommitted changes
        Card {
            visible: root.old !== null || root.pending !== null
            anchors { left: parent.left; right: parent.right; bottom: box.top; bottomMargin: Theme.s }
            height: card.implicitHeight + 2 * Theme.l

            ColumnLayout {
                id: card
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: Theme.l }
                spacing: Theme.s

                RowLayout {
                    spacing: Theme.m
                    Label {
                        Layout.fillWidth: true
                        color: Theme.accent
                        text: root.pending ? root.changes.length + " uncommitted file" + (root.changes.length > 1 ? "s" : "")
                            : root.old?.ai ? "✦ SUPER+A session" : "started by hand"
                    }
                    IconBtn {
                        visible: !root.pending
                        icon: Icons.chevronUp
                        iconSize: 12
                        activeFocusOnTab: false
                        enabled: root.pos > 0
                        onClicked: { root.recall(-1); input.forceActiveFocus() }
                    }
                    Label {
                        visible: !root.pending
                        text: (root.pos + 1) + " / " + root.history.length
                    }
                    IconBtn {
                        visible: !root.pending
                        icon: Icons.chevronDown
                        iconSize: 12
                        activeFocusOnTab: false
                        onClicked: { root.recall(1); input.forceActiveFocus() }
                    }
                }
                Label {
                    visible: !root.pending
                    Layout.fillWidth: true
                    color: Theme.bright
                    text: root.old?.p ?? ""
                }
                Label {
                    visible: !root.pending
                    Layout.fillWidth: true
                    text: root.old ? "started " + root.when(root.old.start) + "  ·  last reply " + root.when(root.old.end)
                        + "  ·  " + root.span(root.old.start, root.old.end) : ""
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Theme.line
                }
                // the last few chats
                Repeater {
                    model: root.pending ? [] : root.old?.turns ?? []
                    ColumnLayout {
                        required property var modelData
                        required property int index
                        Layout.fillWidth: true
                        spacing: Theme.xs
                        Label {
                            Layout.fillWidth: true
                            color: Theme.bright
                            text: "❯ " + modelData.q
                        }
                        Label {
                            Layout.fillWidth: true
                            Layout.leftMargin: Theme.l
                            wrapMode: Text.Wrap
                            maximumLineCount: index === (root.old?.turns.length ?? 0) - 1 ? 4 : 2
                            text: modelData.a || "no reply"
                        }
                    }
                }
                // what it changed
                Rectangle {
                    visible: changed.visible
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: Theme.line
                }
                // its commits, three of them, the picked one among them
                ColumnLayout {
                    id: changed
                    visible: !root.pending && (commitList.count > 0 || files.text !== "")
                    Layout.fillWidth: true
                    spacing: 0
                    readonly property var commits: root.old?.commits ?? []
                    readonly property int from: Math.max(0, Math.min(root.sel - 1, commits.length - 3))
                    Repeater {
                        id: commitList
                        model: root.pending ? [] : changed.commits.slice(changed.from, changed.from + 3)
                        delegate: ListRow {
                            required property var modelData
                            required property int index
                            readonly property int at: changed.from + index
                            Layout.fillWidth: true
                            implicitHeight: Theme.xl
                            indent: Theme.s
                            activeFocusOnTab: false
                            enabled: !modelData.reverted
                            text: (at === root.sel ? "▶ " : "● ") + modelData.s + (modelData.reverted ? "  (reverted)" : "")
                            textColor: at === root.sel ? Theme.bright : Theme.accent
                            color: at === root.sel || hot ? Theme.raised : "transparent"
                            onClicked: { root.sel = at === root.sel ? -1 : at; input.forceActiveFocus() }
                        }
                    }
                    Label {
                        visible: changed.commits.length > 3
                        Layout.leftMargin: Theme.s
                        color: Theme.accent
                        text: changed.commits.length + " commits"
                    }
                    Label {
                        id: files
                        visible: text !== ""
                        Layout.fillWidth: true
                        Layout.leftMargin: Theme.s
                        color: Theme.accent
                        text: (root.old?.files ?? []).length ? "✎ " + root.old.files.join(", ") : ""
                    }
                }
                Label {
                    visible: root.pending !== null
                    Layout.fillWidth: true
                    color: Theme.bright
                    text: root.changes.slice(0, 7).join("\n") + (root.changes.length > 7 ? "\n…" : "")
                }
                RowLayout {
                    visible: root.pending !== null
                    Layout.alignment: Qt.AlignRight
                    spacing: Theme.s
                    BoxBtn { text: "Back"; onClicked: root.pending = null }
                    BoxBtn { text: "Stash"; onClicked: root.answer("stash") }
                    BoxBtn { text: "Commit"; lit: true; onClicked: root.answer("commit") }
                }
            }
        }

        Card {
            id: box
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            height: 64

            RowLayout {
                anchors { fill: parent; margins: Theme.m }
                spacing: Theme.m
                Text {
                    Layout.leftMargin: Theme.s
                    text: root.old ? "↺" : "✦"
                    color: Theme.accent
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 5
                }
                // sunken: type here. An own TextInput: it is read only while asking, and takes Tab, the arrows and S
                Field {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    editing: input.activeFocus && root.pending === null
                    TextInput {
                        id: input
                        anchors { left: parent.left; right: parent.right; margins: Theme.m; verticalCenter: parent.verticalCenter }
                        color: root.pending ? Theme.dim : Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 3
                        focus: true
                        readOnly: root.pending !== null
                        clip: true
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentInk
                        onAccepted: root.submit()
                        Keys.onEscapePressed: {
                            if (root.pending) root.pending = null
                            else root.open = false
                        }
                        Keys.onTabPressed: if (!root.pending) root.pick()
                        Keys.onUpPressed: root.recall(-1)
                        Keys.onDownPressed: root.recall(1)
                        Keys.onPressed: event => {
                            if (root.pending && event.key === Qt.Key_S) { root.answer("stash"); event.accepted = true }
                        }
                        Text {
                            visible: input.text === ""
                            text: root.old ? "reply in this session…" : "what should change?"
                            color: Theme.dim
                            font: input.font
                        }
                    }
                }
                // to the earlier sessions, from the line being typed
                IconBtn {
                    visible: !root.old && !root.pending && root.history.length > 0
                    icon: Icons.chevronUp
                    iconSize: 12
                    activeFocusOnTab: false
                    onClicked: { root.recall(-1); input.forceActiveFocus() }
                }
                // what Enter does
                BoxBtn {
                    visible: !root.pending
                    text: !root.old || input.text !== "" ? "Send" : root.commit ? "Revert" : "Reopen"
                    enabled: root.old !== null || input.text !== ""
                    lit: enabled
                    tone: Theme.text
                    onClicked: root.submit()
                }
            }
        }

        // totals, under the box
        Card {
            visible: root.sessions.length > 0
            anchors { top: box.bottom; topMargin: Theme.s; horizontalCenter: parent.horizontalCenter }
            width: stats.implicitWidth + 2 * Theme.l
            height: stats.implicitHeight + 2 * Theme.s

            RowLayout {
                id: stats
                anchors.centerIn: parent
                spacing: Theme.l
                Label { text: "✦ " + root.made }
                Label { text: "◷ " + (root.secs < 3600 ? Math.round(root.secs / 60) + " min" : (root.secs / 3600).toFixed(1) + " h") + " with Claude Code" }
                Label { text: root.commits + " commit" + (root.commits === 1 ? "" : "s") }
            }
        }

        onVisibleChanged: if (visible) {
            root.pos = root.history.length; root.pending = null; root.changes = []
            list.running = true; status.running = true; count.running = true
            input.text = ""; input.forceActiveFocus()
        }
    }
}
