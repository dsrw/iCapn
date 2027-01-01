// The simulator's self-tests, the list CI runs and people run the same way:
// each one a child node (its own exit code), several at once, a line as each
// ends, the end of a failing one's output, a summary, nonzero if any failed.
//
//   node sim/run_tests.mjs              the engine tests (--fast)
//   node sim/run_tests.mjs --chrome     the editor's, in headless Chrome (CHROME=path)
//   node sim/run_tests.mjs --slow       the emulator's long ones (updates, the heap, lockstep)
//   node sim/run_tests.mjs --match      the emulator against stock rp2040js (hashes, fuzz)
//   node sim/run_tests.mjs --all        all of them
//   node sim/run_tests.mjs --list       what a selection holds, run nothing
//   node sim/run_tests.mjs pads tuner   the tests whose names have these in them (any group)
//   --jobs=N (default: half the CPUs, at most 4), --timeout=MIN (each, default 15)
//
// Needs what the tests need (CLAUDE.md, "Build / flash / test"): build/rulesc,
// ./build_pico.sh's uf2 (and its elf for upload_heap), sim/web/build.sh's
// engines, web/editor/build.sh's editor for --chrome, nim on the PATH, and
// build/old-firmware.uf2 and build/first-layout.uf2 (sim/old_firmware.sh) for
// dfu_selftest. A test whose files are missing fails saying which.
// Logs: build/test-logs/<name>.log.
//
// Not here: sim/esp32_qemu_selftest.mjs (Espressif's QEMU and ESP-IDF), the
// apple/ tests (Xcode), and the measurements (host/compare.mjs, mirror_perf.mjs,
// bench_dual.sh, emu_bench.mjs's timings).

import { spawn } from 'node:child_process';
import { existsSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { availableParallelism } from 'node:os';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const LOGS = join(ROOT, 'build/test-logs');

// What the tests need, and what makes it.
const NEED = {
  uf2: ['sim/icaptain-sim.uf2', './build_pico.sh'],
  nemu: ['build/nemu.wasm', 'sim/web/build.sh'],
  host: ['build/host.wasm', 'sim/web/build.sh'],
  bundle: ['sim/web/sim.bundle.js', 'sim/web/build.sh'],
  rulesc: ['build/rulesc', 'nim c --hints:off -o:build/rulesc tools/rulesc.nim'],
  elf: ['csource/build/icaptain_a.elf', './build_pico.sh'],
  editor: ['web/editor/app/app.js', 'web/editor/build.sh'],
  old: ['build/old-firmware.uf2', 'sim/old_firmware.sh'],
  oldBridge: ['build/old-firmware-bridge.js', 'sim/old_firmware.sh'],
  first: ['build/first-layout.uf2', 'sim/old_firmware.sh d64af7e first-layout'],
  slots640: ['build/slots-640.uf2', 'sim/old_firmware.sh 7bd4f49 slots-640'],
  slots640Bridge: ['build/slots-640-bridge.js', 'sim/old_firmware.sh 7bd4f49 slots-640'],
};
const ENGINES = ['uf2', 'nemu', 'host'];

// `lane`: tests sharing one never run at once (`bridge`: each compiles
// build/connect_bridge.js as it starts).
const t = (group, file, needs, more = {}) => ({ group, file, name: more.name ?? file.replace(/\.mjs$/, ''), needs, ...more });
const TESTS = [
  t('fast', 'web/selftest.mjs', ENGINES),
  t('fast', 'web/selftest.mjs', ENGINES, { name: 'web/selftest (one core)', env: { ICAP_SIM_DUAL: '0' } }),
  t('fast', 'play_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'play_selftest.mjs', [...ENGINES, 'rulesc'], { name: 'play_selftest (one core)', env: { ICAP_SIM_DUAL: '0' } }),
  t('fast', 'mcp/selftest.mjs', ENGINES),
  t('fast', 'mcp/selftest.mjs', ENGINES, { name: 'mcp/selftest (one core)', env: { ICAP_SIM_DUAL: '0' } }),
  t('fast', 'connect_selftest.mjs', ENGINES, { lane: 'bridge' }),
  t('fast', 'learn_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'live_state_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'minilab_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'pad_controls_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'pads_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'pages_selftest.mjs', ENGINES, { lane: 'bridge' }),
  t('fast', 'saved_rigs_selftest.mjs', ENGINES, { lane: 'bridge' }),
  t('fast', 'tuner_selftest.mjs', ENGINES, { lane: 'bridge' }),
  t('fast', 'expression_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'tempo_selftest.mjs', [...ENGINES, 'rulesc']),
  t('fast', 'usb_role_selftest.mjs', ['uf2', 'nemu']),
  t('fast', 'host/mirror_selftest.mjs', ['host', 'rulesc']),
  t('fast', 'host/s3_boards_selftest.mjs', ['host']),

  // (In three: the power cuts are most of it. CI runs each on its own runner.)
  t('slow', 'dfu_selftest.mjs', [...ENGINES, 'old', 'first'], { lane: 'bridge', name: 'dfu_selftest-cuts',
    args: ['--only=cuts'] }),
  t('slow', 'dfu_selftest.mjs', [...ENGINES, 'slots640', 'slots640Bridge'], { lane: 'bridge', name: 'dfu_selftest-shrink',
    args: [`--only=${dfuParts().filter((p) => p.startsWith('shrink')).join(',')}`] }),
  t('slow', 'dfu_selftest.mjs', [...ENGINES, 'old', 'oldBridge', 'first'], { lane: 'bridge', name: 'dfu_selftest-rest',
    args: [`--only=${dfuParts().filter((p) => p !== 'cuts' && !p.startsWith('shrink')).join(',')}`] }),
  t('slow', 'upload_heap_selftest.mjs', [...ENGINES, 'elf'], { lane: 'bridge' }),
  t('slow', 'mirror_lockstep.mjs', [...ENGINES, 'rulesc']),

  ...['app', 'connect', 'device', 'expression', 'gear_change', 'gear_picker', 'minilab', 'onemode', 'pads', 'plugin', 'radio', 'rigs', 'sync', 'tempo']
    .map((n) => t('chrome', `editor_${n}_selftest.mjs`, [...ENGINES, 'bundle', 'editor'])),

  // The emulator one core at a time matches stock rp2040js (CLAUDE.md), and two repeat themselves.
  t('match', null, ['uf2', 'nemu'], { name: 'emu_bench hashes: nemu = rp2040js', run: async (log) => {
    const hashes = (out) => out.match(/hash [0-9a-f]+/g) ?? [];
    const js = await child(['emu_bench.mjs'], {}, log);
    const nemu = await child(['emu_bench.mjs', '--nemu'], {}, log);
    const a = hashes(js.out), b = hashes(nemu.out);
    if (js.code || nemu.code) return `exit ${js.code || nemu.code}`;
    if (a.length === 0 || a.join() !== b.join()) return `rp2040js ${a.join(' ')}; nemu ${b.join(' ')}`;
  } }),
  t('match', 'nemu/fuzz.mjs', ['nemu'], { args: ['300', '1'] }),
  t('match', null, ['uf2', 'nemu'], { name: 'emu_bench --dual: repeats itself', run: async (log) => {
    const r = await child(['emu_bench.mjs', '--nemu', '--dual', '--reps', '2'], {}, log);
    if (r.code) return `exit ${r.code}`;
    if (!/^busy .*midi [1-9]/m.test(r.out)) return 'no MIDI in the busy run';
    if (r.out.includes('NONDETERMINISTIC')) return 'NONDETERMINISTIC';
  } }),
];

// dfu_selftest's parts (its `--only=`), as it runs them.
function dfuParts() {
  return [...readFileSync(join(HERE, 'dfu_selftest.mjs'), 'utf8').matchAll(/await run\('(\w+)'/g)].map((m) => m[1]);
}

const args = process.argv.slice(2);
const opt = (k, d) => { const a = args.find((x) => x.startsWith(`--${k}=`)); return a ? a.slice(k.length + 3) : d; };
const groups = ['fast', 'slow', 'chrome', 'match'].filter((g) => args.includes(`--${g}`));
const words = args.filter((a) => !a.startsWith('--'));
const picked = TESTS.filter((x) => words.length ? words.some((w) => x.name.includes(w))
  : args.includes('--all') || (groups.length ? groups.includes(x.group) : x.group === 'fast'));
const jobs = Math.max(1, Number(opt('jobs', Math.min(4, Math.ceil(availableParallelism() / 2)))));
const timeoutMs = Number(opt('timeout', 15)) * 60_000;

if (args.includes('--list') || picked.length === 0) {
  for (const x of picked) console.log(`${x.group.padEnd(7)} ${x.name}`);
  if (picked.length === 0) console.log('no tests picked');
  exitWhenIdle(picked.length ? 0 : 1);
} else {
  mkdirSync(LOGS, { recursive: true });
  console.log(`${picked.length} tests, ${jobs} at a time`);
  const results = await runAll(picked);
  const failed = results.filter((r) => !r.ok);
  console.log(`\n${results.length - failed.length} passed, ${failed.length} failed` +
    (failed.length ? `: ${failed.map((r) => r.name).join(', ')}` : ''));
  exitWhenIdle(failed.length ? 1 : 0);
}

// A node child in sim/: its exit code and output (also appended to `log`).
function child(argv, env, log) {
  return new Promise((resolve) => {
    const p = spawn(process.execPath, argv, { cwd: HERE, env: { ...process.env, ...env }, stdio: ['ignore', 'pipe', 'pipe'] });
    let out = '';
    const take = (d) => { out += d; log.push(d.toString()); };
    p.stdout.on('data', take);
    p.stderr.on('data', take);
    const timer = setTimeout(() => { log.push(`\n(killed after ${timeoutMs / 60_000} min)\n`); p.kill('SIGKILL'); }, timeoutMs);
    p.on('close', (code, signal) => { clearTimeout(timer); resolve({ code: code ?? (signal ? 128 : 1), out }); });
  });
}

async function runOne(x) {
  const log = [];
  const t0 = performance.now();
  let error;
  const missing = x.needs.map((n) => NEED[n]).filter(([f]) => !existsSync(join(ROOT, f)));
  if (missing.length) error = 'missing ' + missing.map(([f, how]) => `${f} (${how})`).join(', ');
  else if (x.run) error = await x.run(log);
  else {
    const r = await child([x.file, ...(x.args ?? [])], x.env ?? {}, log);
    if (r.code) error = `exit ${r.code}`;
  }
  const secs = (performance.now() - t0) / 1000;
  const text = log.join('');
  writeFileSync(join(LOGS, x.name.replace(/[^\w.-]+/g, '_') + '.log'), text);
  if (error) {
    const tail = text.trimEnd().split('\n').slice(-60).join('\n');
    console.log(`FAIL ${x.name} (${error}, ${secs.toFixed(1)} s)\n${tail.replace(/^/gm, '  | ')}`);
  } else console.log(`ok   ${x.name} (${secs.toFixed(1)} s)`);
  return { name: x.name, ok: !error, secs };
}

async function runAll(list) {
  const queue = [...list];
  const busy = new Set();          // the lanes in use
  const results = [];
  let wake;
  const running = new Set();
  while (queue.length || running.size) {
    const k = queue.findIndex((x) => !x.lane || !busy.has(x.lane));
    if (running.size < jobs && k >= 0) {
      const x = queue.splice(k, 1)[0];
      if (x.lane) busy.add(x.lane);
      const p = runOne(x).then((r) => { results.push(r); running.delete(p); if (x.lane) busy.delete(x.lane); wake?.(); });
      running.add(p);
      continue;
    }
    await new Promise((r) => { wake = r; });
  }
  return results;
}
