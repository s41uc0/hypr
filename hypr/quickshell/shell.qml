import Quickshell
import Quickshell.Hyprland
import QtQuick

// The whole desktop shell: bar, notifications, the SUPER+A prompt, the keybind help.
// Quickshell 0.3.2 does not hot-reload: hypr-apply restarts it after every change here.
ShellRoot {
    // holding SUPER slides out the bar's hidden items (hyprland.lua binds the key to this)
    GlobalShortcut { name: "peek"; onPressed: BarAnchor.peek = true; onReleased: BarAnchor.peek = false }

    BarBackdrop {}
    Bar {}
    Notifications {}
    AiPrompt {}
    Help {}
    Launcher {}
    NetworkPanel {}
    BluetoothPanel {}
    AudioPanel {}
    ClipPanel {}
    ProgressPanel {}
    CalendarPanel {}
    Top2000Panel {}
    SongPanel {}
    DisplayPanel {}
    CastPanel {}
    DesktopStats {}
    ApprovePanel {}
}
