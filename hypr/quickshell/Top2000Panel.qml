import Quickshell
import Quickshell.Io
import QtQuick
import QtQuick.Layouts
import QtQuick.Shapes
import "controls"

// NPO Radio 2 Top 2000 under the bar (click the number): song on air, the DJ and time slot, and a native player.
Scope {
    IpcHandler {
        target: "top2000"
        function toggle(): void { Top2000State.open = !Top2000State.open }
    }

    // the bar says where its item is; the panel opens under it
    Connections {
        target: Top2000State
        function onAnchorXChanged() { if (Top2000State.anchorX >= 0) BarAnchor.set("top2000", Top2000State.anchorX) }
    }

    Panel {
        id: win
        anchorName: "top2000"
        hoverable: true
        open: Top2000State.open
        onDismissed: Top2000State.open = false
        onPinRequested: Top2000State.open = true
        padding: Theme.l
        frame: "#e6001e"
        implicitWidth: 320
        implicitHeight: col.implicitHeight + 2 * padding

        Rectangle {
            id: card
            anchors { fill: parent; margins: 1 - win.padding }    // the whole panel inside the frame
            clip: true
            // blackish grey, a touch lighter at the top
            gradient: Gradient {
                GradientStop { position: 0.0; color: "#2a2a2e" }
                GradientStop { position: 1.0; color: "#17171a" }
            }

            // snow: plain items moved by animations on the render thread, only while the panel is up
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
                        running: win.shown && card.height > 0 && card.width > 0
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
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: win.padding - 1 }
                spacing: Theme.s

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
                    Layout.topMargin: Theme.s
                    spacing: 0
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
                    // the hover card leaves the slots out
                    visible: win.pinned
                    Layout.topMargin: Theme.s
                    spacing: Theme.s
                    Repeater {
                        model: Top2000State.slots
                        delegate: RowLayout {
                            required property var modelData
                            Layout.fillWidth: true
                            spacing: Theme.m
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
                // the shared button with this panel's white outline instead of its own colours
                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Theme.s
                    spacing: Theme.m
                    PanelButton {
                        id: playButton
                        Layout.fillWidth: true
                        implicitHeight: Theme.control
                        color: Top2000State.playing ? "#ffffff" : playHover.hovered ? "#33ffffff" : "transparent"
                        border.color: "#ffffff"
                        border.width: 2
                        onClicked: Top2000State.toggle()
                        HoverHandler { id: playHover }
                        Row {
                            anchors.centerIn: parent
                            spacing: Theme.s
                            Icon {
                                anchors.verticalCenter: parent.verticalCenter
                                path: Top2000State.playing ? Icons.stop : Icons.play
                                filled: true
                                size: 13
                                color: playText.color
                            }
                            Text {
                                id: playText
                                text: Top2000State.playing ? "stop" : "play"
                                color: Top2000State.playing ? "#e6001e" : "#ffffff"
                                font.family: Theme.barFont; font.weight: Font.Bold; font.pixelSize: Theme.fontSize
                            }
                        }
                        // focus ring, outside the white edge
                        Rectangle { anchors.fill: parent; anchors.margins: -3; color: "transparent"; border.color: Theme.yellow; border.width: 2; visible: Nav.ringed(playButton) }
                    }
                    // video toggle: a camera icon; on, the visual radio plays in its own window
                    PanelButton {
                        id: videoButton
                        implicitWidth: Theme.xxl
                        implicitHeight: Theme.control
                        color: Top2000State.video ? "#ffffff" : videoHover.hovered ? "#33ffffff" : "transparent"
                        border.color: "#ffffff"
                        border.width: 2
                        // video starts playing on its own; switching it off goes back to audio
                        onClicked: Top2000State.toggleVideo()
                        HoverHandler { id: videoHover }
                        // a drawn camera (a font glyph is never quite centred): body and lens, 15x10 in the middle
                        Item {
                            id: cam
                            anchors.centerIn: parent
                            width: 15; height: 10
                            readonly property color ink: Top2000State.video ? "#e6001e" : "#ffffff"
                            Rectangle { x: 0; y: 0; width: 10; height: 10; color: cam.ink }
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
                        Rectangle { anchors.fill: parent; anchors.margins: -3; color: "transparent"; border.color: Theme.yellow; border.width: 2; visible: Nav.ringed(videoButton) }
                    }
                }
            }
        }
    }
}
