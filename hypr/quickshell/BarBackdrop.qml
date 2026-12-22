import Quickshell
import Quickshell.Wayland
import QtQuick

// The bar's background as a window of its own: under the spectrogram (hypr-spectro maps its
// surface on the same strip right after this one, see SpectrumState) and under the bar itself,
// which only carries the text and icons on a transparent window, created last. Same layer as the
// bar, above the windows: a background below them would be blurred into the top of translucent
// windows and darkened by their shadows. Nothing reserves space here (the bar does).
Variants {
    model: Quickshell.screens

    PanelWindow {
        required property var modelData
        screen: modelData

        anchors { top: true; left: true; right: true }
        implicitHeight: Theme.barHeight
        exclusionMode: ExclusionMode.Ignore
        WlrLayershell.namespace: "hypr-bar-backdrop"
        color: "transparent"

        BarBackground {
            anchors.fill: parent
            output: modelData
        }
    }
}
