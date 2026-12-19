import QtQuick
import QtQuick.Layouts

// one text item in the bar, with even spacing
Text {
    color: Theme.text
    font.family: Theme.barFont
    font.pixelSize: Theme.fontSize
    leftPadding: 14
    rightPadding: 14
    verticalAlignment: Text.AlignVCenter
    Layout.fillHeight: true
}
