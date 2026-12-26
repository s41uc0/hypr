import Quickshell
import QtQuick

// The lock screen, in a Quickshell process of its own (qs -p ~/.config/hypr/quickshell-lock),
// so that a crash or restart of the main shell (quickshell/) neither unlocks the session nor
// takes the lock down. If this process dies while locked, the compositor keeps the session
// locked (ext-session-lock); nothing here unlocks on exit. Theme.qml is a symlink to the
// main shell's palette. Lock: `qs -p ~/.config/hypr/quickshell-lock ipc call lock lock`.
ShellRoot {
    // loaded on its own: it needs QtMultimedia, and a missing module must show in the log
    Loader { source: "Lock.qml" }
}
