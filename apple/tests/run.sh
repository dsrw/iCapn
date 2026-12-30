#!/bin/sh
# RigFolder.swift's tests, on this Mac (tests/main.swift).
set -e
cd "$(dirname "$0")/.."
out="${TMPDIR:-/tmp}/icapn-rigfolder-tests"
swiftc -O -o "$out" iCapn/RigFolder.swift tests/main.swift -framework WebKit
"$out"
