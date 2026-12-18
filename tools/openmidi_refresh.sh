#!/usr/bin/env bash
# Refresh db/openmidi/ (the vendored snapshot of OpenMIDI's data, db/openmidi/NOTICE) from
# upstream, then rewrite the editor's Known gear and db/openmidi-diffs.md from it:
#   tools/openmidi_refresh.sh [ref]          # a branch, tag or commit; master by default
#   OPENMIDI_CLONE=/path/to/openmidi tools/openmidi_refresh.sh   # an existing clone, as it is
# Only data/ (less .DS_Store) and LICENSE are copied; UPSTREAM records the commit.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/.."
DEST="$ROOT/db/openmidi"
URL="https://github.com/Morningstar-Engineering/openmidi"
REF="${1:-master}"

if [[ -n "${OPENMIDI_CLONE:-}" ]]; then
  SRC="$OPENMIDI_CLONE"
else
  TMP="$(mktemp -d)"
  trap 'rm -rf "$TMP"' EXIT
  git -C "$TMP" init -q openmidi
  SRC="$TMP/openmidi"
  git -C "$SRC" fetch -q --depth 1 "$URL" "$REF"
  git -C "$SRC" checkout -q FETCH_HEAD
fi
[[ -f "$SRC/data/mapping.json" && -f "$SRC/data/all.json" && -f "$SRC/LICENSE" ]] || {
  echo "not an OpenMIDI checkout: $SRC" >&2; exit 1; }

rm -rf "$DEST/data"
mkdir -p "$DEST"
rsync -a --exclude .DS_Store "$SRC/data/" "$DEST/data/"
cp "$SRC/LICENSE" "$DEST/LICENSE"
{
  echo "repository: $URL"
  echo "commit: $(git -C "$SRC" rev-parse HEAD)"
  echo "date: $(git -C "$SRC" log -1 --format=%cI)"
  echo "copied: data/ (less .DS_Store), LICENSE"
} > "$DEST/UPSTREAM"
echo ">> db/openmidi: $(git -C "$SRC" rev-parse --short HEAD), $(find "$DEST/data/brands" -name '*.yaml' | wc -l | tr -d ' ') devices"

cd "$ROOT"
nim c -r --hints:off -o:build/gear_library tools/gear_library.nim
