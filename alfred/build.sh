#!/bin/sh
# Packs alfred/src into build/Bookmarks.alfredworkflow.
set -eu
cd "$(dirname "$0")/src"
out=../../build/Bookmarks.alfredworkflow
mkdir -p "$(dirname "$out")"
rm -f "$out"
zip -qX "$out" info.plist bookmarks.js icon.png
echo "Built build/Bookmarks.alfredworkflow"
