import Quickshell
import Quickshell.Io
import Quickshell.Hyprland
import Quickshell.Wayland
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes

// NPO Radio 2 Top 2000 under the bar (click the number): song on air, the DJ and time slot, and a native player.
Scope {
    IpcHandler {
        target: "top2000"
        function toggle(): void { Top2000State.open = !Top2000State.open }
    }

    HyprlandFocusGrab {
        windows: [win]
        active: Top2000State.open
        onCleared: Top2000State.open = false
    }

    PanelWindow {
        id: win
        visible: Top2000State.open
        // centred under the bar item, kept on the screen; the right edge when the item's place is not known
        anchors { top: true; left: Top2000State.anchorX >= 0; right: Top2000State.anchorX < 0 }
        margins {
            top: Theme.barHeight + 4
            right: 6
            left: Math.max(6, Math.min((win.screen ? win.screen.width : 1280) - implicitWidth - 6, Top2000State.anchorX - implicitWidth / 2))
        }
        implicitWidth: 320
        implicitHeight: col.implicitHeight + 24
        color: "transparent"
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.layer: WlrLayer.Overlay
        WlrLayershell.keyboardFocus: WlrKeyboardFocus.OnDemand

        Keys.onEscapePressed: Top2000State.open = false

        Rectangle {
            id: card
            anchors.fill: parent
            radius: 8
            border.color: "#e6001e"
            border.width: 1
            clip: true
            // blackish grey, a touch lighter at the top
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#2a2a2e" }
                GradientStop { position: 1.0; color: "#17171a" }
            }

            // snow: plain items moved by animations on the render thread, only while the panel is open
            Repeater {
                model: 34
                delegate: Rectangle {
                    id: flake
                    required property int index
                    readonly property real size: 2 + (index * 7 % 4)
                    readonly property real baseX: (index * 37 % 100) / 100 * card.width
                    width: size; height: size; radius: size / 2
                    color: "white"
                    opacity: 0.35 + (index * 13 % 6) / 10
                    x: baseX
                    // every flake starts somewhere along its way, so opening shows snow already falling
                    readonly property real start: (index * 53 % 100) / 100
                    readonly property int fall: 3500 + (index * 331 % 3500)
                    y: start * card.height
                    ParallelAnimation {
                        running: Top2000State.open
                        loops: Animation.Infinite
                        SequentialAnimation {
                            NumberAnimation { target: flake; property: "y"; to: card.height; duration: Math.max(1, flake.fall * (1 - flake.start)) }
                            SequentialAnimation {   // later rounds fall the whole way from the top
                                loops: Animation.Infinite
                                NumberAnimation { target: flake; property: "y"; from: -flake.size; to: card.height; duration: flake.fall }
                            }
                        }
                        SequentialAnimation {
                            loops: Animation.Infinite
                            NumberAnimation { target: flake; property: "x"; to: flake.baseX + 10; duration: 900 + flake.index * 17 % 600; easing.type: Easing.InOutSine }
                            NumberAnimation { target: flake; property: "x"; to: flake.baseX - 10; duration: 900 + flake.index * 17 % 600; easing.type: Easing.InOutSine }
                        }
                    }
                }
            }

            ColumnLayout {
                id: col
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 12 }
                spacing: 6

                RowLayout {
                    Layout.fillWidth: true
                    Image {
                        source: Qt.resolvedUrl("npo_radio2_logo.svg")
                        sourceSize.height: 52    // drawn at twice the size so it stays sharp when scaled
                        Layout.preferredHeight: 26
                        Layout.preferredWidth: 39
                        fillMode: Image.PreserveAspectFit
                        smooth: true
                    }
                    Text {
                        text: "Top 2000"
                        color: "#ffffff"; font.weight: Font.Black; font.family: Theme.barFont; font.pixelSize: Theme.fontSize + 1
                        Layout.fillWidth: true
                    }
                    Text {
                        visible: Top2000State.number !== ""
                        text: "#" + Top2000State.number
                        color: "#ffffff"; font.weight: Font.Black; font.family: Theme.barFont; font.pixelSize: 26
                    }
                }
                Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#80ffffff" }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 1
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        text: Top2000State.title === "" ? "no song info" : Top2000State.title
                        color: "#ffffff"; font.bold: true; font.family: Theme.barFont; font.pixelSize: Theme.fontSize + 2
                    }
                    Text {
                        Layout.fillWidth: true
                        wrapMode: Text.Wrap
                        visible: Top2000State.artist !== ""
                        text: Top2000State.artist
                        color: "#c8c8ce"; font.family: Theme.barFont; font.pixelSize: Theme.fontSize
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 9
                    Repeater {
                        model: Top2000State.slots
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: 8
                            Text {
                                text: modelData.time
                                Layout.preferredWidth: 96
                                color: modelData.now ? "#ffffff" : "#a9a9b0"
                                font.family: Theme.barFont; font.pixelSize: Theme.fontSize; font.bold: modelData.now
                            }
                            Text {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: modelData.who
                                color: modelData.now ? "#ffffff" : "#a9a9b0"
                                font.family: Theme.barFont; font.pixelSize: Theme.fontSize; font.bold: modelData.now
                            }
                        }
                    }
                }
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: 4
                    spacing: 8
                    Rectangle {
                        Layout.fillWidth: true
                        implicitHeight: 30
                        radius: 15
                        color: Top2000State.playing ? "#ffffff" : "transparent"
                        border.color: "#ffffff"
                        border.width: 2
                        Text {
                            anchors.centerIn: parent
                            text: Top2000State.playing ? "■  stop" : "▶  play"
                            color: Top2000State.playing ? "#e6001e" : "#ffffff"
                            font.family: Theme.barFont; font.weight: Font.Bold; font.pixelSize: Theme.fontSize
                        }
                        MouseArea { anchors.fill: parent; onClicked: Top2000State.toggle() }
                    }
                    // video toggle: a small round dot with a camera icon; on, the visual radio plays in its own window
                    Rectangle {
                        implicitWidth: 30
                        implicitHeight: 30
                        radius: 15
                        color: Top2000State.video ? "#ffffff" : "transparent"
                        border.color: "#ffffff"
                        border.width: 2
                        // a drawn camera (a font glyph is never quite centred): body and lens, 15x10 in the middle
                        Item {
                            id: cam
                            anchors.centerIn: parent
                            width: 15; height: 10
                            readonly property color ink: Top2000State.video ? "#e6001e" : "#ffffff"
                            Rectangle { x: 0; y: 0; width: 10; height: 10; radius: 2; color: cam.ink }
                            Shape {
                                anchors.fill: parent
                                preferredRendererType: Shape.CurveRenderer
                                ShapePath {
                                    fillColor: cam.ink; strokeColor: "transparent"
                                    startX: 11; startY: 5
                                    PathLine { x: 15; y: 1 }
                                    PathLine { x: 15; y: 9 }
                                    PathLine { x: 11; y: 5 }
                                }
                            }
                        }
                        // video starts playing on its own; switching it off goes back to audio
                        MouseArea { anchors.fill: parent; onClicked: Top2000State.toggleVideo() }
                    }
                }
            }
        }
    }
}
