import Quickshell
import QtQuick
import QtQuick.Effects

// an application icon in one colour: the logo from hypr-app-icons when there is one, else the theme's
// symbolic (or tray) variant,
// whitened and tinted like StatIcon; otherwise the normal icon turned to greyscale
Item {
    id: root
    property string name: ""          // icon name, or a path / image url (tray icons)
    property color color: Theme.text
    property int size: 18
    implicitWidth: size
    implicitHeight: size

    readonly property bool direct: name.indexOf("/") >= 0 || name.indexOf(":") >= 0
    readonly property string mono: {
        if (direct || name === "") return ""
        // the name as it is, its last dotted part (com.discordapp.Discord -> discord),
        // without dashes (visual-studio-code -> visualstudiocode) and without a suffix (spotify-client)
        const low = name.toLowerCase()
        const bases = [low, low.split(".").pop(), low.replace(/[-_ ]/g, ""), low.replace(/-(client|desktop|bin|stable|browser|launcher)$/, "")]
        // the default terminal ($TERMINAL, set in hyprland.lua) gets the generic terminal icon
        const term = (Quickshell.env("TERMINAL") || "").split("/").pop().toLowerCase()
        if (term !== "" && bases.includes(term)) {
            const t = Quickshell.iconPath("utilities-terminal-symbolic", true)
            if (t !== "") return t
        }
        for (const suffix of ["-hyprmono", "-symbolic", "-tray", "-panel"])
            for (const b of bases) {
                const p = Quickshell.iconPath(b + suffix, true)
                if (p !== "") return p
            }
        return ""
    }

    Image {
        id: glyph
        visible: false
        anchors.fill: parent
        sourceSize: Qt.size(root.size * 2, root.size * 2)
        source: root.mono !== "" ? root.mono
              : root.direct ? root.name
              : Quickshell.iconPath(root.name, "application-x-executable")
    }
    MultiEffect {
        anchors.fill: glyph
        source: glyph
        saturation: root.mono !== "" ? 0 : -1
        contrast: root.mono !== "" ? 0 : 0.15
        brightness: root.mono !== "" ? 1 : 0
        colorization: root.mono !== "" ? 1 : 0
        colorizationColor: root.color
        // a soft dark edge, so the logo keeps its shape on a light bar
        shadowEnabled: true
        shadowColor: "#000000"
        shadowOpacity: 0.55
        shadowBlur: 0.5
        shadowVerticalOffset: 1
    }
}
