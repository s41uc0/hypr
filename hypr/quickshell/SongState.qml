pragma Singleton
import QtQuick
import Quickshell.Services.Mpris

// What the bar and the song applet (SongPanel) share.
QtObject {
    property bool open: false
    property bool scanning: false
    signal scan()       // the note was clicked
    property bool auto: false    // automatic listening is on
    property string title: ""    // the song recognised as playing, shown in the bar ("" when there is none)
    property string artist: ""
    property string cover: ""    // album art URL of that song
    // what automatic mode itself recognised, and in which channel ({channel: "system" or the mixer output's node,
    // title, artist, cover}); null for anything else. A cast of that channel shows it (CastState).
    property var heard: null

    // the bar shows one thing that is playing: the recognised song, else what a playing program says itself
    // (MPRIS), with the program's name where it has no artist
    readonly property var player: Mpris.players.values.find(p => p.isPlaying && p.trackTitle !== "") || null
    readonly property string shownTitle: title !== "" ? title : player ? player.trackTitle : ""
    readonly property string shownArtist: title !== "" ? artist : player ? player.trackArtist || player.identity : ""
    readonly property string shownCover: title !== "" ? cover : player ? String(player.trackArtUrl) : ""
}
