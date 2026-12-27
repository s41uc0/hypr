#!/bin/sh
# cast.py with its dependencies. With hypr-session installed (nix/packages.nix) they are all on the PATH
# (hypr-cast-python: pychromecast, pyatv, numpy; wf-recorder, ffmpeg, avahi ...). Without it the python and
# wf-recorder are built once from nixpkgs and remembered in the state dir (scan needs only python3 + avahi).
state="${XDG_STATE_HOME:-$HOME/.local/state}/hypr-ai"; env="$state/cast-env"
here=$(dirname "$0")
# a window that stays on the desktop is captured by our own wincap.c: built once (again when the source changes)
case "$*" in *" window:"*":0"*)
    mkdir -p "$state"
    HYPR_WINCAP="$state/wincap-$(cksum < "$here/wincap.c" | cut -d' ' -f1)"
    export HYPR_WINCAP
    [ -x "$HYPR_WINCAP/bin/hypr-wincap" ] || nix build -o "$HYPR_WINCAP" --impure --expr \
        'let p = (builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}; in p.runCommandCC "hypr-wincap" { nativeBuildInputs = [ p.pkg-config p.wayland-scanner ]; buildInputs = [ p.wayland ]; } "
            for x in ext-foreign-toplevel-list ext-image-capture-source ext-image-copy-capture; do
                xml=${p.wayland-protocols}/share/wayland-protocols/staging/$x/$x-v1.xml
                wayland-scanner client-header $xml $x-v1-client-protocol.h
                wayland-scanner private-code $xml $x-v1.c
            done
            mkdir -p $out/bin
            $CC -O3 -I. -o $out/bin/hypr-wincap ${'"$(realpath "$here/wincap.c")"'} *.c \$(pkg-config --cflags --libs wayland-client)
        "' || exit 1
esac
if command -v hypr-cast-python >/dev/null 2>&1; then exec hypr-cast-python "$here/cast.py" "$@"; fi
if [ "$1" = scan ]; then exec python3 "$here/cast.py" "$@"; fi
if [ ! -s "$env" ] || ! [ -x "$(sed -n 1p "$env")/bin/python3" ] || ! "$(sed -n 1p "$env")/bin/python3" -c "import numpy" 2>/dev/null; then
    mkdir -p "$state"
    py=$(nix build --no-link --print-out-paths --impure --expr \
        'let p = (builtins.getFlake "nixpkgs").legacyPackages.${builtins.currentSystem}; in p.python3.withPackages (ps: [ ps.pychromecast ps.pyatv ps.numpy ])') || exit 1
    wf=$(nix build --no-link --print-out-paths nixpkgs#wf-recorder) || exit 1
    printf '%s\n%s\n' "$py" "$wf" > "$env"
fi
py=$(sed -n 1p "$env"); wf=$(sed -n 2p "$env")
PATH="$wf/bin:$PATH" exec "$py/bin/python3" "$here/cast.py" "$@"
