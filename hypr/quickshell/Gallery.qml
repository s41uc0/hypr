import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import "controls"

// Every shared control in every state, to try them: `qs ipc call gallery toggle`. Not part of the
// desktop otherwise: nothing is built until it is asked for.
Scope {
    id: root
    property bool open: false

    IpcHandler {
        target: "gallery"
        function toggle(): void { root.open = !root.open }
    }

    LazyLoader {
        active: root.open

        Panel {
            id: win
            anchorName: "gallery"
            centered: true
            open: root.open
            onDismissed: root.open = false
            padding: Theme.l
            implicitWidth: 900
            implicitHeight: Math.min((win.screen ? win.screen.height : 800) - Theme.barHeight - 20, col.implicitHeight + 2 * padding)

            property real vol: 0.8
            property real talk: 0
            property bool on: true
            property int lower: 50
            property var tab: "screen"
            property var device: "laptop"
            property var exit: "none"
            property string last: ""
            Timer { interval: 40; running: true; repeat: true; onTriggered: win.talk = 0.45 + 0.2 * Math.sin(Date.now() / 90) + 0.1 * Math.sin(Date.now() / 37) }

            component Label: Text {
                color: Theme.dim
                font.family: Theme.font
                font.pixelSize: Theme.fontSize
                Layout.preferredWidth: 130
            }
            component Line: RowLayout {
                property alias label: l.text
                Layout.fillWidth: true
                spacing: Theme.m
                Label { id: l }
            }

            Flickable {
                anchors.fill: parent
                contentHeight: col.implicitHeight
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: col
                    width: parent.width
                    spacing: Theme.m

                    Line {
                        label: "Btn"
                        Btn { text: "Button"; onClicked: win.last = "Button" }
                        Btn { text: "Chosen"; lit: true; onClicked: win.last = "Chosen" }
                        Btn { text: "Off"; enabled: false }
                        Btn { icon: Icons.cast; text: "With icon" }
                        Btn { square: true; icon: Icons.plus }
                        Btn { square: true; icon: Icons.volumeMuted; lit: true }
                        Item { Layout.fillWidth: true }
                        Text { text: win.last; color: Theme.dim; font.family: Theme.font; font.pixelSize: Theme.fontSize }
                    }
                    Line {
                        label: "IconBtn"
                        IconBtn { icon: Icons.prev; filled: true; iconSize: 13; onClicked: win.last = "previous" }
                        IconBtn { icon: Icons.play; filled: true; iconSize: 14; tone: Theme.bright; onClicked: win.last = "play" }
                        IconBtn { icon: Icons.next; filled: true; iconSize: 13 }
                        IconBtn { icon: Icons.close; iconSize: 13 }
                        IconBtn { icon: Icons.grip; filled: true; lit: true }
                        IconBtn { icon: Icons.rotate; enabled: false }
                        Item { Layout.preferredWidth: Theme.xl }
                        Item {
                            implicitWidth: 36; implicitHeight: 34
                            Icon { anchors.centerIn: parent; path: Icons.bell; size: 17 }
                            Badge { count: 3; x: 18; y: 3 }
                        }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        label: "NumberField"
                        NumberField { suffix: "%"; value: win.lower; to: 150; onCommitted: v => win.lower = v }
                        NumberField { prefix: "lower"; suffix: "%"; value: win.lower; to: 100; zeroDim: true; onCommitted: v => win.lower = v }
                        NumberField { suffix: "%"; value: 0; zeroDim: true }
                        NumberField { suffix: "%"; value: 100; enabled: false }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        label: "TextField"
                        TextField { prefix: "name"; value: "Stream"; maxLength: 16; valid: text.trim() !== ""; onCommitted: t => win.last = "named " + t }
                        TextField { password: true; placeholder: "password for Larkspur"; holdsEscape: true; onAccepted: win.last = "password entered" }
                        TextField { value: "disabled"; enabled: false; Layout.preferredWidth: 120 }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        label: "Dropdown"
                        Dropdown {
                            current: win.device
                            listWidth: 300
                            lineColor: win.device === "tv" ? Theme.live : "transparent"
                            items: [
                                { id: "laptop", text: "Laptop speakers", icon: Icons.speaker, detail: "this laptop", group: "Sound devices" },
                                { id: "head", text: "Headphones", icon: Icons.headphones, detail: "Bluetooth", group: "Sound devices" },
                                { id: "dock", text: "Dock line out, a very long name that does not fit at all", icon: Icons.speaker, detail: "USB", group: "Sound devices" },
                                { id: "tv", text: "Living room TV", icon: Icons.tv, detail: "Chromecast", group: "Cast" },
                                { id: "kitchen", text: "Kitchen", icon: Icons.speaker, detail: "AirPlay", group: "Cast" },
                                { id: "bed", text: "Bedroom TV", icon: Icons.tv, detail: "not paired", group: "Cast", enabled: false }
                            ]
                            onPicked: id => win.device = id
                        }
                        Dropdown {
                            current: win.exit
                            items: [{ id: "none", text: "None" }, { id: "nas", text: "nas", detail: "100.71.12.9" }, { id: "pi", text: "pi-garden", detail: "100.71.12.23" }]
                            onPicked: id => win.exit = id
                        }
                        Dropdown {
                            label: "Add channel"
                            items: ["Discord", "Firefox", "Spotify", "mpv", "SuperTuxKart", "kitty", "USB microphone", "Laptop microphone", "Music output", "Call output"].map(n => ({ id: n, text: n }))
                            onPicked: id => win.last = "added " + id
                        }
                        Dropdown { label: "Empty"; items: [] }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        label: "Switch"
                        Switch { text: "Spectrogram"; checked: win.on; onToggled: win.on = !win.on }
                        Switch { checked: !win.on; onToggled: win.on = !win.on }
                        Switch { text: "Off limits"; enabled: false }
                        Item { Layout.fillWidth: true }
                    }
                    Line {
                        label: "Segmented"
                        Segmented {
                            model: [{ id: "screen", text: "Screen" }, { id: "new", text: "New screen" }, { id: "audio", text: "Audio", trailingIcon: Icons.cast }]
                            current: win.tab
                            onPicked: id => win.tab = id
                        }
                        Segmented {
                            Layout.fillWidth: true
                            fill: true
                            model: ["Saver", "Balanced", "Performance"]
                            current: "Balanced"
                        }
                    }
                    Line {
                        label: "VolumeSlider"
                        VolumeSlider { Layout.fillWidth: true; value: win.vol; peak: win.talk; onMoved: v => win.vol = v; onMuteToggled: win.on = !win.on; muted: !win.on }
                        NumberField { suffix: "%"; value: win.vol * 100; to: 150; onCommitted: v => win.vol = v / 100 }
                    }
                    Line {
                        label: "ducked"
                        VolumeSlider { Layout.fillWidth: true; value: win.vol; gain: 1 - win.lower / 100; peak: win.talk * 0.7; onMoved: v => win.vol = v }
                        NumberField { prefix: "lower"; suffix: "%"; value: win.lower; onCommitted: v => win.lower = v }
                    }
                    Line {
                        label: "muted"
                        VolumeSlider { Layout.fillWidth: true; value: win.vol; muted: true; onMoved: v => win.vol = v }
                        VolumeSlider { Layout.preferredWidth: 200; value: 0.35; to: 1 }
                    }
                    Line {
                        label: "ListRow"
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 0
                            ListRow { Layout.fillWidth: true; heading: true; text: "Paired" }
                            ListRow { Layout.fillWidth: true; icon: Icons.headphones; text: "Headphones"; detail: "82%"; lit: true; action: "forget"; confirm: true; onClicked: win.last = "headphones"; onSecondary: win.last = "forgot headphones" }
                            ListRow { Layout.fillWidth: true; icon: Icons.keyboard; text: "A keyboard with a name that goes on and on until it has to be cut off"; detail: "64%"; action: "forget"; confirm: true }
                            ListRow { Layout.fillWidth: true; icon: Icons.phone; text: "Phone"; enabled: false }
                            ListRow { Layout.fillWidth: true; text: "Bluetooth"; Switch { checked: win.on; onToggled: win.on = !win.on } }
                        }
                    }
                    Line {
                        label: "DangerButton"
                        DangerButton { onConfirmed: win.last = "removed" }
                        DangerButton { text: "Forget"; question: "Forget?"; onConfirmed: win.last = "forgot" }
                        DangerButton { enabled: false }
                        Item { Layout.fillWidth: true }
                    }
                    Item { implicitHeight: Theme.xxl }
                }
            }
        }
    }
}
