import QtQuick
import ".."

// Put inside a bar item: it tells BarAnchor where the item is (its panel opens under it, also from a
// key) and whether it is hovered (its hover card). `name` is the panel's `anchorName`.
Item {
    id: slot
    property string name: ""
    property bool inRow: false    // in a layout, which places only what is visible
    anchors.fill: parent
    Component.onCompleted: if (name !== "") BarAnchor.register(name, slot)
    Component.onDestruction: { BarAnchor.hover(name, false); BarAnchor.unregister(name, slot) }
    HoverHandler {
        onHoveredChanged: {
            if (hovered) BarAnchor.set(slot.name, slot.mapToItem(null, slot.width / 2, 0).x)
            BarAnchor.hover(slot.name, hovered)
        }
    }
}
