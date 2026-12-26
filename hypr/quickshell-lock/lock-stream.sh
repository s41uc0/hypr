#!/usr/bin/env bash
# Keeps Logistics (the YouTube playlist, 107 parts, ~843 h) downloaded for the lock screen:
# only 3-minute chunks from the saved position up to HYPR_LOCK_AHEAD_MIN (default 120) minutes
# ahead, plus one behind; everything else is deleted. Low priority, waits for the network.
# Writes ~/.cache/hypr-lock/timeline.tsv ("id<TAB>seconds<TAB>offset" per part) and
# chunks/<part>-<chunk>.mp4, which Lock.qml plays. The film position (seconds into the whole
# film) is ~/.local/state/hypr-lock/position, written by Lock.qml.
url=${HYPR_LOCK_PLAYLIST:-https://www.youtube.com/playlist?list=PLJUn5ZRCEXamUuAOpJ5VyTb0PA5_Pqlzw}
ahead=${HYPR_LOCK_AHEAD_MIN:-120}
height=${HYPR_LOCK_HEIGHT:-720}
jobs=${HYPR_LOCK_JOBS:-3}
chunk=180

cache=${XDG_CACHE_HOME:-$HOME/.cache}/hypr-lock
state=${XDG_STATE_HOME:-$HOME/.local/state}/hypr-lock
mkdir -p "$cache/chunks" "$state"
tl=$cache/timeline.tsv

for tool in yt-dlp ffmpeg flock; do
    command -v "$tool" >/dev/null || { echo "lock-stream: $tool not found" >&2; exit 1; }
done

# one instance; a restarted shell waits for the old one to notice its parent is gone
exec 9>"$cache/.lock"
flock 9
parent=$PPID
alive() { [ -d "/proc/$parent" ]; }

refresh_timeline() {
    if [ -s "$tl" ] && [ -z "$(find "$tl" -mtime +7 2>/dev/null)" ]; then return 0; fi
    local raw
    raw=$(yt-dlp --flat-playlist --yes-playlist --print $'%(id)s\t%(duration)s' "$url" 2>/dev/null) || return 1
    awk -F'\t' '$2 > 0 { printf "%s\t%d\t%d\n", $1, $2, off; off += $2 }' <<<"$raw" > "$tl.new" \
        && [ -s "$tl.new" ] && mv "$tl.new" "$tl"
}

download() { # part chunk
    local i=$1 c=$2 s e
    s=$((c * chunk)); e=$((s + chunk)); [ "$e" -gt "${durs[i]}" ] && e=${durs[i]}
    rm -f "$cache/chunks/dl-$i-$c."*
    nice -n 19 ionice -c3 yt-dlp --no-playlist --quiet --no-warnings \
        -f "bv*[height<=$height][vcodec^=avc1][protocol=https]/bv*[height<=$height][protocol=https]/bv*[height<=$height]/b[height<=$height]" \
        --download-sections "*$s-$e" --remux-video mp4 \
        -o "$cache/chunks/dl-$i-$c.%(ext)s" "https://www.youtube.com/watch?v=${ids[i]}" || return 1
    [ -f "$cache/chunks/dl-$i-$c.mp4" ] || return 1
    mv "$cache/chunks/dl-$i-$c.mp4" "$cache/chunks/$i-$c.mp4"
}

while alive; do
    refresh_timeline || { sleep 60; continue; }
    ids=(); durs=(); offs=(); total=0
    while IFS=$'\t' read -r id d o; do ids+=("$id"); durs+=("$d"); offs+=("$o"); total=$((o + d)); done < "$tl"
    [ "$total" -gt 0 ] || { sleep 60; continue; }

    pos=$(cat "$state/position" 2>/dev/null); pos=$(( ${pos:-0} % total ))
    i=$((${#ids[@]} - 1)); while [ "${offs[i]}" -gt "$pos" ]; do i=$((i - 1)); done
    c=$(( (pos - offs[i]) / chunk ))

    # the wanted chunks in play order, wrapping at the end of the film; one behind is kept
    want=(); keep=()
    pc=$((c - 1)); pi=$i
    if [ "$pc" -lt 0 ]; then pi=$(( (i + ${#ids[@]} - 1) % ${#ids[@]} )); pc=$(( (durs[pi] + chunk - 1) / chunk - 1 )); fi
    keep+=("$pi-$pc.mp4")
    for ((n = 0; n < ahead * 60 / chunk; n++)); do
        want+=("$i $c"); keep+=("$i-$c.mp4")
        c=$((c + 1))
        if [ $((c * chunk)) -ge "${durs[i]}" ]; then i=$(( (i + 1) % ${#ids[@]} )); c=0; fi
    done
    for f in "$cache/chunks/"*; do
        b=${f##*/}
        case "$b" in dl-*) continue ;; esac
        [[ " ${keep[*]} " == *" $b "* ]] || rm -f "$f"
    done

    # the next missing chunks, a few at a time (one connection is slow); the position is
    # looked at again after each round
    # the chunk being played comes first and alone, so it gets all the bandwidth
    n=$jobs; [ -f "$cache/chunks/${want[0]// /-}.mp4" ] || n=1
    todo=()
    for w in "${want[@]}"; do
        set -- $w
        [ -f "$cache/chunks/$1-$2.mp4" ] || todo+=("$w")
        [ "${#todo[@]}" -ge "$n" ] && break
    done
    [ "${#todo[@]}" -gt 0 ] || { sleep 30; continue; }
    ok=0
    for w in "${todo[@]}"; do
        set -- $w
        download "$1" "$2" &
    done
    for _ in "${todo[@]}"; do wait -n && ok=1; done
    [ "$ok" = 1 ] || sleep 60
done
