#!/bin/sh
# Last.fm scrobbling of recognised songs (SongPanel.qml).
#   lastfm.sh auth                       one time: asks for your API key + secret, opens the approval page, saves a session
#   lastfm.sh now ARTIST TITLE           "now playing"
#   lastfm.sh scrobble ARTIST TITLE TS   scrobble (TS: unix time the song started)
# Credentials: ${XDG_STATE_HOME:-~/.local/state}/hypr-ai/lastfm.conf (API_KEY, API_SECRET, SESSION_KEY), mode 600.
# Create an API account (any name) at https://www.last.fm/api/account/create
conf="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-ai/lastfm.conf"
api=https://ws.audioscrobbler.com/2.0/
[ -f "$conf" ] && . "$conf"

# call METHOD key=value...  (signed; sorted by key, values raw in the signature, urlencoded in the body)
call() {
    method=$1; shift
    sig=$(printf '%s\n' "api_key=$API_KEY" "method=$method" "$@" ${SESSION_KEY:+"sk=$SESSION_KEY"} | LC_ALL=C sort \
        | awk -F= '{k=$1; sub(/^[^=]*=/,""); printf "%s%s", k, $0}')
    sig=$(printf '%s%s' "$sig" "$API_SECRET" | md5sum | cut -d' ' -f1)
    set -- "api_key=$API_KEY" "method=$method" "$@" ${SESSION_KEY:+"sk=$SESSION_KEY"}
    args=
    for kv in "$@"; do args="$args --data-urlencode $(printf '%s' "$kv" | sed "s/'/'\\\\''/g; s/^/'/; s/\$/'/")"; done
    eval curl -sf -m 15 -X POST "$api" $args --data-urlencode "api_sig=$sig" -d format=json
}

case $1 in
auth)
    printf 'API key: '; read -r API_KEY; printf 'Shared secret: '; read -r API_SECRET
    SESSION_KEY=
    token=$(call auth.getToken | jq -er .token) || { echo "getToken failed: wrong key or secret?"; exit 1; }
    url="https://www.last.fm/api/auth/?api_key=$API_KEY&token=$token"
    echo "Approve access in the browser: $url"; xdg-open "$url" >/dev/null 2>&1
    printf 'Press Enter once approved... '; read -r _
    SESSION_KEY=$(call auth.getSession token="$token" | jq -er .session.key) || { echo "not approved"; exit 1; }
    mkdir -p "$(dirname "$conf")"; umask 077
    printf 'API_KEY=%s\nAPI_SECRET=%s\nSESSION_KEY=%s\n' "$API_KEY" "$API_SECRET" "$SESSION_KEY" > "$conf"
    echo "saved $conf" ;;
now)      [ -n "$SESSION_KEY" ] && call track.updateNowPlaying artist="$2" track="$3" >/dev/null ;;
scrobble) [ -n "$SESSION_KEY" ] && call track.scrobble "artist[0]=$2" "track[0]=$3" "timestamp[0]=$4" >/dev/null ;;
*) echo "usage: $0 auth | now ARTIST TITLE | scrobble ARTIST TITLE TS" >&2; exit 2 ;;
esac
