pragma Singleton
import QtQuick

// What the bar and the song applet (SongPanel) share.
QtObject {
    property bool open: false
    property bool auto: false    // automatic listening is on
    property string now: ""      // "title – artist" of the song recognised as playing, shown in the bar
}
