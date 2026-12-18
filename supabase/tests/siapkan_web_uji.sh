#!/bin/bash
# Salinan web untuk uji UI: mydtgd-auth.js diarahkan ke emulator lokal (localhost:8787).
cd "$(dirname "$0")/../.." || exit 1
W=${1:-/home/claude/web}
rm -rf "$W"; mkdir -p "$W"
cp -r sipintas js css index.html assets "$W"/ 2>/dev/null
sed -i 's#https://gijdcrfrdhohenujudgc.supabase.co#http://localhost:8787#' "$W/js/mydtgd-auth.js"
echo "web uji: $W"
