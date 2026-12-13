#!/bin/bash
# Rebuild slides.pdf and notes.pdf with Chrome (Windows Chrome from WSL by default).
#   ./build.sh            both PDFs
#   ./build.sh pptx       slides.pptx (once: npm install --prefix pptx)
#   ./build.sh shots DIR  one PNG per slide into DIR, to check the layout (animations off: ?still)
# Env: CHROME (path to the browser).
set -euo pipefail
cd "$(dirname "$0")"
CHROME=${CHROME:-/mnt/c/Program Files/Google/Chrome/Application/chrome.exe}
[ -x "$CHROME" ] || { echo "error: Chrome not found, set CHROME=" >&2; exit 1; }
p() { if command -v wslpath > /dev/null; then wslpath -w "$1"; else echo "$1"; fi; }
url() { local w; w=$(p "$PWD/$1"); w=${w//\\//}; case $w in //*) echo "file:$w" ;; /*) echo "file://$w" ;; *) echo "file:///$w" ;; esac; }
chrome() { "$CHROME" --headless=new --disable-gpu --hide-scrollbars "$@" 2>&1 | tail -1; }
if [ "${1:-}" = pptx ]; then
    CHROME=$CHROME node pptx/extract.mjs && node pptx/build.js
elif [ "${1:-}" = shots ]; then
    out=$(realpath "$2"); n=$(grep -c '<section class="slide' slides.html)
    for i in $(seq 1 "$n"); do
        png=$out/s$(printf %02d "$i").png
        touch "$png"
        # The window frame takes some height: 1280x820 leaves the slide at full size.
        chrome --window-size=1280,820 --screenshot="$(p "$png")" "$(url slides.html)?still#$i" > /dev/null
    done
    ls "$out"
else
    touch slides.pdf notes.pdf
    chrome --no-pdf-header-footer --window-size=1600,1000 --print-to-pdf="$(p "$PWD/slides.pdf")" "$(url slides.html)"
    chrome --no-pdf-header-footer --print-to-pdf="$(p "$PWD/notes.pdf")" "$(url notes.html)"
fi
