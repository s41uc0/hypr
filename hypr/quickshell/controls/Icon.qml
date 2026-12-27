import QtQuick
import QtQuick.Shapes
import ".."

// A one-colour icon from a path on a 24x24 grid (Icons.qml).
Item {
    id: icon
    property string path: ""
    property color color: Theme.text
    property int size: 16
    property real stroke: 2         // on the 24 grid
    property bool filled: false
    implicitWidth: size
    implicitHeight: size

    Shape {
        width: 24; height: 24
        anchors.centerIn: parent
        scale: icon.size / 24
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeColor: icon.filled ? "transparent" : icon.color
            strokeWidth: icon.filled ? 0 : icon.stroke
            fillColor: icon.filled ? icon.color : "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathSvg { path: icon.path }
        }
    }
}
