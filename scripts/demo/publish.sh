#!/usr/bin/env bash
# hypr-demo publish: the captures in out/ as the page's media in docs/media (sizes the page and README use).
# Stills become WebP (the hero also AVIF) at their own size and smaller ones, never larger; clips are copied
# (hypr-demo already made them web-ready) with a WebP poster.
#   publish.sh OUT_DIR DOCS_MEDIA_DIR
set -euo pipefail
out=$1 media=$2
mkdir -p "$media"

webp() { # src dst [width]
    ffmpeg -loglevel error -y -i "$1" ${3:+-vf "scale=$3:-2:flags=lanczos"} -c:v libwebp -quality 84 -compression_level 6 "$2"
}
avif() { # src dst width
    ffmpeg -loglevel error -y -i "$1" -vf "scale=$3:-2:flags=lanczos,format=yuv420p" -c:v libaom-av1 -still-picture 1 -crf 28 -cpu-used 5 "$2"
}

if [ -f "$out/hero.png" ]; then
    for w in 960 1600 2560; do webp "$out/hero.png" "$media/hero-$w.webp" "$w"; avif "$out/hero.png" "$media/hero-$w.avif" "$w"; done
fi
[ -f "$out/mixer.png" ] && { webp "$out/mixer.png" "$media/mixer-1880.webp"; webp "$out/mixer.png" "$media/mixer-940.webp" 940; }
[ -f "$out/lock.png" ] && { webp "$out/lock.png" "$media/lock-2560.webp"; webp "$out/lock.png" "$media/lock-1280.webp" 1280; }
for s in top2000 notify network display; do
    [ -f "$out/$s.png" ] && webp "$out/$s.png" "$media/$s.webp"
done
for c in duck cast ai; do
    [ -f "$out/$c.mp4" ] || continue
    cp "$out/$c.mp4" "$media/$c.mp4"
    webp "$out/$c-poster.png" "$media/$c-poster.webp"
done
[ -f "$out/duck.gif" ] && cp "$out/duck.gif" "$media/duck.gif"
ls -l "$media" | awk 'NR > 1 { printf "%8d KB  %s\n", $5 / 1024, $9 }'
