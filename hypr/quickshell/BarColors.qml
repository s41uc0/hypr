pragma Singleton
import Quickshell
import Quickshell.Io
import QtQuick

// Switch of the dynamic bar background (BarBackground.qml): `qs ipc call bar toggle`.
Scope {
    property bool dynamicBar: true

    IpcHandler {
        target: "bar"
        function toggle(): void { dynamicBar = !dynamicBar }
    }
}
