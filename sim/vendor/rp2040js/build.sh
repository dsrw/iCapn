#!/usr/bin/env bash
# Rebuild the vendored rp2040js (sim/vendor/rp2040js/dist) from upstream + fast-core.patch.
#
#   ./vendor/rp2040js/build.sh            # from sim/: clone the tag, patch, test, build
#   KEEP=dir ./vendor/rp2040js/build.sh   # use (or leave) the checkout in dir
#
# Rebasing onto a newer upstream: set TAG, run with KEEP, fix up the patch in that checkout
# until `npx vitest run` passes, then regenerate the patch there with
#   git add -N . && git diff "$TAG" -- src > <sim>/vendor/rp2040js/fast-core.patch
# and run this again. Then check the sim against stock (README: "Fast core").
set -euo pipefail
TAG="${TAG:-v1.4.3}"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${KEEP:-$(mktemp -d)}"

if [[ ! -d "$WORK/rp2040js/.git" ]]; then
  git clone --quiet --depth 1 --branch "$TAG" https://github.com/wokwi/rp2040js.git "$WORK/rp2040js"
  git -C "$WORK/rp2040js" apply "$HERE/fast-core.patch"
fi
cd "$WORK/rp2040js"
npm ci --ignore-scripts --silent
npx vitest run
npx tsc --outDir dist/esm --declaration false --sourceMap false

rm -rf "$HERE/dist"
mkdir -p "$HERE/dist"
cp -R dist/esm "$HERE/dist/esm"
cp LICENSE "$HERE/LICENSE"
[[ -n "${KEEP:-}" ]] || rm -rf "$WORK"
echo ">> built: $HERE/dist/esm ($TAG + fast-core.patch)"
