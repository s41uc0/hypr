#!/bin/sh
# Prints a fresh, signed stream URL for the NPO Radio 2 visual radio (video + audio, no DRM).
# The live page carries a token URL; it gives a player token, and the player API answers with the stream link.
# The link expires, so ask again for every start.
page=$(curl -sf -m 15 https://www.nporadio2.nl/live) || exit 1
tokenurl=$(printf '%s' "$page" | grep -o 'https://play-api\.nporadio\.nl/play/[^"\\]*' | head -1)
[ -n "$tokenurl" ] || exit 1
ptoken=$(curl -sf -m 15 "$tokenurl" | jq -r .playerToken) || exit 1
curl -sf -m 15 -X POST https://prod.npoplayer.nl/stream-link \
    -H "Authorization: $ptoken" -H 'Content-Type: application/json' \
    -H 'Origin: https://www.nporadio2.nl' -H 'Referer: https://www.nporadio2.nl/' \
    -d '{"profileName":"hls","drmType":"none","referrerUrl":"https://www.nporadio2.nl/live"}' \
    | jq -er .stream.streamURL
