pragma Singleton
import QtQuick

// One muted palette for everything (Nord, like the window borders). Change it here.
QtObject {
    readonly property color bg: "#2e3440"
    readonly property color bgAlt: "#3b4252"
    readonly property color line: "#4c566a"
    readonly property color text: "#d8dee9"
    readonly property color dim: "#6c7689"
    readonly property color bright: "#ffffff"
    readonly property color accent: "#81a1c1"
    readonly property color red: "#bf616a"
    readonly property color green: "#a3be8c"
    readonly property color yellow: "#ebcb8b"
    readonly property color purple: "#b48ead"
    readonly property color card: "#343b49"
    readonly property string font: "JetBrainsMono Nerd Font"
    readonly property string barFont: "Adwaita Sans"
    readonly property int fontSize: 13
    readonly property int barHeight: 30
}
