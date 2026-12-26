pragma Singleton
import QtQuick

// What the bar and the song applet (SongPanel) share.
QtObject {
    property bool open: false
    property bool scanning: false
    signal scan()       // the note was clicked
    signal nothing()    // that scan found nothing
    property bool auto: false    // automatic listening is on
    property string title: ""    // the song recognised as playing, shown in the bar ("" when there is none)
    property string artist: ""
    property string cover: ""    // album art URL of that song
}
