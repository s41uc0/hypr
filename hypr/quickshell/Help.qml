import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import "controls"

// SUPER+CTRL+ALT+H: every keybind, read live from Hyprland, type to filter.
Scope {
    id: root
    property bool open: false
    property var entries: []

    IpcHandler {
        target: "help"
        function toggle(): void { root.open = !root.open }
    }

    function mods(m) {
        let s = ""
        if (m & 64) s += "SUPER + "
        if (m & 4) s += "CTRL + "
        if (m & 8) s += "ALT + "
        if (m & 1) s += "SHIFT + "
        return s
    }

    Process {
        id: binds
        command: ["hyprctl", "binds", "-j"]
        stdout: StdioCollector {
            onStreamFinished: {
                const out = []
                for (const b of JSON.parse(text)) {
                    const d = b.description || ""
                    if (d.startsWith(".")) continue
                    const key = b.key.replace("mouse:272", "left mouse").replace("mouse:273", "right mouse").replace("bracketleft", "[").replace("bracketright", "]")
                    out.push({
                        keys: (b.submap ? "[" + b.submap + "] " : "") + root.mods(b.modmask) + key,
                        desc: d === "" ? "(no description)" : d
                    })
                }
                root.entries = out
            }
        }
    }

    PanelWindow {
        visible: root.open
        implicitWidth: 880
        implicitHeight: 560
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible) { search.text = ""; binds.running = true; search.forceActiveFocus() }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.border
            border.width: 1

            ColumnLayout {
                anchors { fill: parent; margins: Theme.l }
                spacing: Theme.m

                // the sunken field of the shared controls; an own TextInput, as Escape closes at once here
                Field {
                    Layout.fillWidth: true
                    implicitHeight: Theme.xxl
                    editing: search.activeFocus
                    Icon {
                        id: glass
                        anchors { left: parent.left; leftMargin: Theme.m; verticalCenter: parent.verticalCenter }
                        path: Icons.search
                        color: Theme.dim
                    }
                    TextInput {
                        id: search
                        anchors { left: glass.right; right: parent.right; leftMargin: Theme.m; rightMargin: Theme.m; verticalCenter: parent.verticalCenter }
                        color: Theme.bright
                        font.family: Theme.font
                        font.pixelSize: Theme.fontSize + 3
                        focus: true
                        clip: true
                        selectionColor: Theme.accent
                        selectedTextColor: Theme.accentInk
                        Keys.onEscapePressed: root.open = false
                        Keys.onReturnPressed: root.open = false
                        // the list scrolls with the arrows while the filter keeps the focus
                        function scroll(dy) { helpList.contentY = Math.max(0, Math.min(Math.max(0, helpList.contentHeight - helpList.height), helpList.contentY + dy)) }
                        Keys.onUpPressed: scroll(-40)
                        Keys.onDownPressed: scroll(40)
                        Keys.onPressed: e => {
                            if (e.key === Qt.Key_PageUp) { scroll(-helpList.height); e.accepted = true }
                            else if (e.key === Qt.Key_PageDown) { scroll(helpList.height); e.accepted = true }
                        }
                        Text {
                            visible: search.text === ""
                            text: "filter keybinds"
                            color: Theme.dim
                            font: search.font
                        }
                    }
                }

                ListView {
                    id: helpList
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: Theme.xs
                    model: root.entries.filter(e => (e.keys + " " + e.desc).toLowerCase().includes(search.text.toLowerCase()))
                    delegate: RowLayout {
                        required property var modelData
                        width: ListView.view.width
                        spacing: Theme.l
                        Text {
                            Layout.preferredWidth: 260
                            text: modelData.keys
                            color: Theme.accent
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                        }
                        Text {
                            Layout.fillWidth: true
                            text: modelData.desc
                            color: Theme.text
                            font.family: Theme.font
                            font.pixelSize: Theme.fontSize
                            elide: Text.ElideRight
                        }
                    }
                }
            }
        }
    }
}
