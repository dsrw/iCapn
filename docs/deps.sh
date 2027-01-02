#!/bin/sh
# The docs' Nim libraries (nimibook and what it needs) into build/docs-deps (not in git): nimib
# 0.3.12 and nimibook 0.3.1, the ones enu's docs theme (docs/enuib.nim there) was written for. docs/build.sh runs this; run it again to refetch.
set -e
cd "$(dirname "$0")/.."
D=build/docs-deps
mkdir -p "$D"
get() {   # name url commit
  if [ "$(git -C "$D/$1" rev-parse HEAD 2>/dev/null)" = "$3" ]; then return; fi
  rm -rf "$D/$1"
  git init -q "$D/$1"
  git -C "$D/$1" fetch -q --depth 1 "$2" "$3"
  git -C "$D/$1" checkout -q FETCH_HEAD
}
get nimib     https://github.com/pietroppeter/nimib          54541820232ee41cfa719fac002c718f5e7d628d
get nimibook  https://github.com/pietroppeter/nimibook       1405553199b12915a502df8b871ffe86dcfc5e91
get mustache  https://github.com/soasme/nim-mustache         1677949a848fc126a0716a67bba2c6217205255c
get markdown  https://github.com/soasme/nim-markdown         5a7a7bafd1da23b25332316a7b888e6586f4177a
get parsetoml https://github.com/NimParsers/parsetoml        d297f5a81be2472905d367aa675dcbbca6e7a5d2
get jsony     https://github.com/treeform/jsony              ea811bec7fa50f5abd3088ba94cda74285e93f18
get fusion    https://github.com/nim-lang/fusion             0b0a0273b8df860cd54e3fcca7bb4c617244ac77
