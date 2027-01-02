#!/bin/sh
# The docs (nimibook, with enu's docs theme) into build/docs: `docs/build.sh`, then open
# build/docs/index.html (or serve the repo: tools/serve.py, /build/docs/).
set -e
cd "$(dirname "$0")"
sh ./deps.sh
rm -rf ../build/docs
nim r --nimcache:../build/nc_docs/book book.nim init
nim r --nimcache:../build/nc_docs/book book.nim build
# nimibook's assets (book.js runs the menu and theme buttons; clipboard.min.js the code copy
# buttons), then ours over them (the theme's CSS).
mkdir -p ../build/docs/assets
cp -r ../build/docs-deps/nimibook/src/nimibook/assets/. ../build/docs/assets/
cp -r book/assets/. ../build/docs/assets/
cp ../web/icon.svg ../web/icon-180.png ../build/docs/assets/
# The screenshots (docs/shots: node docs/shots/all.mjs makes them)
[ -d book/images ] && cp -r book/images ../build/docs/
echo ">> docs: build/docs/index.html"
