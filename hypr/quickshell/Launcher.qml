import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts

// SUPER+D: app launcher. Type to filter, Up/Down to pick, Enter to start, Esc to close.
Scope {
    id: root
    property bool open: false

    IpcHandler {
        target: "launcher"
        function toggle(): void { root.open = !root.open }
    }

    function matches(text) {
        const q = text.toLowerCase().trim()
        const apps = Array.from(DesktopEntries.applications.values).filter(a => !a.noDisplay)
        const scored = []
        for (const a of apps) {
            const name = a.name.toLowerCase()
            let s = -1
            if (q === "") s = 0
            else if (name.startsWith(q)) s = 3
            else if (name.includes(q)) s = 2
            else if ((a.genericName + " " + Array.from(a.keywords).join(" ")).toLowerCase().includes(q)) s = 1
            if (s >= 0) scored.push({ app: a, score: s })
        }
        scored.sort((x, y) => y.score - x.score || x.app.name.localeCompare(y.app.name))
        return scored.map(x => x.app)
    }

    function launch(app) {
        if (!app) return
        root.open = false
        app.execute()
    }

    PanelWindow {
        visible: root.open
        implicitWidth: 560
        implicitHeight: 440
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive

        onVisibleChanged: if (visible) { search.text = ""; list.currentIndex = 0; search.forceActiveFocus() }

        Rectangle {
            anchors.fill: parent
            color: Theme.bg
            border.color: Theme.line
            border.width: 1

            ColumnLayout {
                anchors { fill: parent; margins: 14 }
                spacing: 12

                TextInput {
                    id: search
                    Layout.fillWidth: true
                    color: Theme.bright
                    font.family: Theme.font
                    font.pixelSize: Theme.fontSize + 3
                    focus: true
                    clip: true
                    selectionColor: Theme.accent
                    onTextChanged: list.currentIndex = 0
                    Keys.onEscapePressed: root.open = false
                    Keys.onReturnPressed: root.launch(list.model[list.currentIndex])
                    Keys.onEnterPressed: root.launch(list.model[list.currentIndex])
                    Keys.onDownPressed: list.currentIndex = Math.min(list.currentIndex + 1, list.count - 1)
                    Keys.onUpPressed: list.currentIndex = Math.max(list.currentIndex - 1, 0)
                    Text {
                        visible: search.text === ""
                        text: "run application"
                        color: Theme.dim
                        font: search.font
                    }
                }

                ListView {
                    id: list
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true
                    spacing: 2
                    currentIndex: 0
                    model: root.open ? root.matches(search.text) : []
                    delegate: Rectangle {
                        required property var modelData
                        required property int index
                        width: ListView.view.width
                        height: 32
                        color: index === list.currentIndex ? Theme.bgAlt : "transparent"

                        RowLayout {
                            anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                            spacing: 10
                            Image {
                                Layout.preferredWidth: 20
                                Layout.preferredHeight: 20
                                source: Quickshell.iconPath(modelData.icon, "application-x-executable")
                                sourceSize: Qt.size(20, 20)
                            }
                            Text {
                                Layout.fillWidth: true
                                text: modelData.name
                                color: index === list.currentIndex ? Theme.bright : Theme.text
                                font.family: Theme.font
                                font.pixelSize: Theme.fontSize
                                elide: Text.ElideRight
                            }
                        }
                        MouseArea {
                            anchors.fill: parent
                            onClicked: root.launch(modelData)
                        }
                    }
                }
            }
        }
    }
}
