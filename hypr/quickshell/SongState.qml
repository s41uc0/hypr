pragma Singleton
import QtQuick

// What the bar and the song applet (SongPanel) share.
QtObject {
    property bool open: false
    property bool auto: false    // automatic listening is on
}
