#!/usr/bin/env bash
# Before/after for the emulated second core: emu_bench's session (boot to the
# first full frame, a busy stretch of input, 10 s idle, the busy stretch again)
# on the Nim emulator, single-core ("before": the emulator as it was, its
# hashes rp2040js's) and dual-core ("after"), in wasm under node (what the page
# and the tools run) and natively. Best wall time of REPS runs per phase.
#
#   sim/bench_dual.sh [reps]        (default 5)
#   BUILD=1 sim/bench_dual.sh       build the firmware and the emulator first
#   PAUSE_PID=<pid> sim/bench_dual.sh   SIGSTOP that process for the runs only
#                                       (resumed on exit, failure or ^C)
#
# Prints a markdown table: wall ms per phase and how much faster dual is.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
REPS="${1:-5}"
OUT="$(mktemp -d)"

if [[ "${BUILD:-}" == 1 ]]; then
  (cd "$ROOT" && ./build_pico.sh | grep '>> built')
  "$HERE/nemu/build.sh" | tail -1
  "$HERE/nemu/build.sh" native | tail -1
fi
for f in "$ROOT/build/nemu.wasm" "$ROOT/build/nemu-emu-bench" "$HERE/icaptain-sim.uf2"; do
  [[ -e "$f" ]] || { echo "missing $f (BUILD=1 $0)" >&2; exit 1; }
done

if [[ -n "${PAUSE_PID:-}" ]]; then
  trap 'kill -CONT "$PAUSE_PID" 2>/dev/null || true' EXIT INT TERM
  kill -STOP "$PAUSE_PID"
fi

cd "$HERE"
node emu_bench.mjs --nemu --reps "$REPS" --json > "$OUT/wasm-single.json"
node emu_bench.mjs --nemu --dual --reps "$REPS" --json > "$OUT/wasm-dual.json"
for mode in single dual; do
  for ((i = 0; i < REPS; i++)); do
    "$ROOT/build/nemu-emu-bench" "--$mode" >> "$OUT/native-$mode.txt"
  done
done

if [[ -n "${PAUSE_PID:-}" ]]; then
  kill -CONT "$PAUSE_PID"
  trap - EXIT INT TERM
fi

node - "$OUT" "$REPS" <<'EOF'
const fs = require('fs');
const [dir, reps] = process.argv.slice(2);
const wasm = (m) => Object.fromEntries(JSON.parse(fs.readFileSync(`${dir}/wasm-${m}.json`)).map((p) => [p.name, p]));
const native = (m) => {
  const best = {};
  for (const line of fs.readFileSync(`${dir}/native-${m}.txt`, 'utf8').split('\n')) {
    const r = line.match(/^(\w+)\s+wall\s+([\d.]+) ms.*hash (\w+)/);
    if (!r) continue;
    const [, name, ms, hash] = r;
    const b = best[name];
    if (b && b.hash !== hash) b.hash += ' (NONDETERMINISTIC)';
    if (!b || +ms < b.wallMs) best[name] = { wallMs: +ms, hash: b?.hash.includes('NON') ? b.hash : hash };
  }
  return best;
};
const cols = [['wasm', wasm('single'), wasm('dual')], ['native', native('single'), native('dual')]];
console.log(`best of ${reps}; wall ms per phase (lower is better); dual vs single as a speed ratio\n`);
console.log('| phase | ' + cols.map(([n]) => `${n} single | ${n} dual | ${n} dual/single speed`).join(' | ') + ' |');
console.log('|---|' + cols.map(() => '---:|---:|---:|').join(''));
for (const ph of ['boot', 'busy', 'idle', 'busy2']) {
  console.log(`| ${ph} | ` + cols.map(([, s, d]) =>
    `${s[ph].wallMs} | ${d[ph].wallMs} | ${(s[ph].wallMs / d[ph].wallMs).toFixed(2)}x`).join(' | ') + ' |');
}
console.log('\nhashes (single must equal `node sim/emu_bench.mjs` on rp2040js; dual must repeat):');
for (const [n, s, d] of cols) {
  console.log(`${n.padEnd(6)} single ${['boot', 'busy', 'idle', 'busy2'].map((p) => s[p].hash).join(' ')}`);
  console.log(`${n.padEnd(6)} dual   ${['boot', 'busy', 'idle', 'busy2'].map((p) => d[p].hash).join(' ')}`);
}
EOF
rm -rf "$OUT"
