import Quickshell

// The whole desktop shell: bar, notifications, the SUPER+A prompt, the keybind help.
// Quickshell reloads this live whenever a file in this directory changes.
ShellRoot {
    Bar {}
    Notifications {}
    AiPrompt {}
    Help {}
}
