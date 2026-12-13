#!/bin/bash
# Render ../slides.pptx to JPEGs with LibreOffice (QA only). Usage: pptx/qa.sh OUTDIR [dpi]
set -euo pipefail
out=$1; dpi=${2:-60}
cd "$(dirname "$0")/.."
rm -rf "$out"; mkdir -p "$out"
timeout 300 soffice --headless --convert-to pdf --outdir "$out" slides.pptx > /dev/null 2>&1
pdftoppm -jpeg -r "$dpi" "$out/slides.pdf" "$out/s"
