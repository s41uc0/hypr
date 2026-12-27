pragma Singleton
import QtQuick

// One muted palette for everything (Nord, like the window borders), and the sizes and timings the
// controls share. Change it here. quickshell-lock/Theme.qml is a symlink to this file.
QtObject {
    // surfaces
    readonly property color bg: "#2e3440"           // panels and rows
    readonly property color bgAlt: "#3b4252"        // a card on a panel
    readonly property color well: "#232833"         // anything typed in, slider tracks
    readonly property color wellHover: "#1c212a"
    readonly property color wellEdge: "#1b1f28"     // the top inner edge of a well
    readonly property color raised: "#4c566a"       // anything pressed
    readonly property color raisedHover: "#5b6780"  // the same, under the pointer
    readonly property color edgeLight: "#66728a"    // top edge of a raised control
    readonly property color edgeDark: "#3a4355"     // bottom edge of a raised control
    readonly property color pressEdge: "#323a49"    // top edge of a pressed one
    readonly property color border: "#6f7c93"       // outline of a panel
    readonly property color line: "#4c566a"         // separators
    readonly property color card: "#343b49"
    // text. dim stays readable on bg, bgAlt and well; on raised use text
    readonly property color text: "#e5e9f0"
    readonly property color dim: "#b6c1d2"
    readonly property color bright: "#ffffff"
    readonly property color badText: "#ffb3b8"      // an invalid value in a field
    readonly property color focusRing: "#eceff4"
    readonly property color knob: "#d8dee9"         // a slider's handle
    readonly property color knobOff: "#8a95a9"      // a switch that is off, and under the pointer
    readonly property color knobOffHover: "#cdd5e2"
    // meaning; every colour comes with a second cue (a thicker line, an icon, a position)
    readonly property color accent: "#81a1c1"       // normal, selected
    readonly property color accentHover: "#93b2d1"
    readonly property color accentLight: "#a9c4de"
    readonly property color accentDark: "#5f7f9f"
    readonly property color accentInk: "#1f2530"     // text on accent, change, bad and live
    readonly property color change: "#e0956f"       // being changed, by the person or automatically
    readonly property color changeDim: "#6b4a3c"
    readonly property color bad: "#e06c75"          // wrong or dangerous
    readonly property color live: "#a3be8c"         // live, connected, good
    readonly property color setDim: "#5d7690"       // a set volume that is not sounding (muted)
    readonly property color setDimAlt: "#34404f"
    readonly property color red: bad
    readonly property color green: live
    readonly property color yellow: "#ebcb8b"
    readonly property color purple: "#b48ead"

    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property string barFont: "Adwaita Sans"
    readonly property int fontSize: 13
    readonly property int fontSmall: 11

    // spacing: nothing else for padding, margins and gaps
    readonly property int xs: 4
    readonly property int s: 6
    readonly property int m: 10
    readonly property int l: 16
    readonly property int xl: 26
    readonly property int xxl: 42

    // sizes; corners are square everywhere
    readonly property int control: 34
    readonly property int channelRow: 46
    readonly property int barHeight: 36

    readonly property real volumeMax: 1.5

    // motion: all ease-out (Easing.OutCubic); `motion: false` turns it all off
    readonly property bool motion: true
    readonly property int hoverMs: motion ? 120 : 0
    readonly property int openMs: motion ? 160 : 0
    readonly property int moveMs: motion ? 220 : 0

    // hover cards: how long on a bar item before one opens, and after leaving before it closes
    readonly property int hoverOpen: 250
    readonly property int hoverClose: 300
}
