import Quickshell
import QtQuick

// The whole desktop shell: bar, notifications, the SUPER+A prompt, the keybind help.
// Quickshell reloads this live whenever a file in this directory changes.
ShellRoot {
    Bar {}
    Notifications {}
    AiPrompt {}
    Help {}
    Launcher {}
    DesktopStats {}
    // loaded on its own: it needs QtMultimedia, and a missing module must not take the bar down
    Loader { source: "Lock.qml" }
}
