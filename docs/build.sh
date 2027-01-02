#!/bin/sh
# The docs (nimibook, with enu's docs theme) into build/docs: `docs/build.sh`, then open
# build/docs/index.html (or serve the repo: tools/serve.py, /build/docs/).
set -e
cd "$(dirname "$0")"
sh ./deps.sh
rm -rf ../build/docs
nim r --nimcache:../build/nc_docs/book book.nim init
nim r --nimcache:../build/nc_docs/book book.nim build
cp -r book/assets ../build/docs/
echo ">> docs: build/docs/index.html"
