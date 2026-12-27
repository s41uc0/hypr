import QtQuick
import ".."

// A few choices next to each other (and tabs). Each is a focus stop of its own, so Left and Right
// walk them. Bind `current` and change it in `picked`.
Row {
    id: seg
    // strings, or { id, text, icon, trailingIcon, enabled }
    property var model: []
    property var current: undefined
    property bool fill: false           // share `width` equally
    signal picked(var id)
    spacing: 2

    // the keyboard onto the chosen one
    function focusCurrent() {
        for (let i = 0; i < rep.count; i++) { const b = rep.itemAt(i); if (b && b.lit) b.forceActiveFocus() }
    }

    // by index, so a changed model keeps the buttons and the focus
    Repeater {
        id: rep
        model: seg.model.length
        delegate: Btn {
            required property int index
            readonly property var entry: seg.model[index] === undefined ? "" : seg.model[index]
            readonly property var key: typeof entry === "string" ? entry : entry.id
            text: typeof entry === "string" ? entry : (entry.text || "")
            icon: entry.icon || ""
            trailingIcon: entry.trailingIcon || ""
            enabled: entry.enabled !== false
            lit: seg.current === key
            padding: seg.fill ? 8 : 14
            width: seg.fill ? (seg.width - seg.spacing * (seg.model.length - 1)) / seg.model.length : implicitWidth
            onClicked: seg.picked(key)
        }
    }
}
