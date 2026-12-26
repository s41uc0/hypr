import Quickshell
import QtQuick

// The whole desktop shell: bar, notifications, the SUPER+A prompt, the keybind help.
// Quickshell 0.3.2 does not hot-reload: hypr-apply restarts it after every change here.
ShellRoot {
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
}
