pragma Singleton
import Quickshell
import Quickshell.Bluetooth
import QtQuick

// Open state of BluetoothPanel.qml and what its bar item shows.
Scope {
    property bool panelOpen: false
    readonly property var devices: Bluetooth.defaultAdapter ? Bluetooth.defaultAdapter.devices.values : []
    readonly property bool connected: devices.some(d => d.connected)
    // being paired or connected (orange)
    readonly property bool connecting: devices.some(d => d.pairing || d.state === BluetoothDeviceState.Connecting)
}
