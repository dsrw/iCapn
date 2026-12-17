// Mirror mode's lockstep proof (MIRROR.md): two host engines, A a whole pedal
// (which records core1's passes once a stream's wanted: icap_mirror_want, as
// core0 for an editor; its ring, icap_mirror_take), B core1 alone
// (icap_mirror_boot) fed A's stream pass by pass. Once B has taken the
// stream's start (its SYNC), after every pass the two must show exactly the
// same thing: the same frame signature, the same hash of core1's whole state
// (src/icaptain/model_hash.nim), and the same framebuffer, byte for byte (and
// the stream's own CHECKs must agree). Runs a set of scenarios, B joining
// mid-session, a new start mid-menu and a ring that overflows among them, and
// reports the stream's bytes/s.
//
//   node host/mirror_selftest.mjs [outDir]
//   ICAP_MIRROR_SABOTAGE=1 node host/mirror_selftest.mjs   (one pass's clock off by 1 ms: it must fail)
//     (needs ../build/host.wasm and ../build/rulesc; writes B's screen per
//     scenario as PNGs to outDir, a temp dir by default)

import { readFileSync, writeFileSync, mkdtempSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { hostModule } from '../engine.mjs';
import { HostCore, instantiateHost } from './host-core.mjs';
import { ST7789 } from '../st7789.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..', '..');
const outDir = resolve(process.argv[2] ?? mkdtempSync(join(tmpdir(), 'icap-mirror-')));
mkdirSync(outDir, { recursive: true });

function compile(docPath, edit) {
  const dir = mkdtempSync(join(tmpdir(), 'icap-mirror-doc-'));
  let path = docPath;
  if (edit) {
    const doc = JSON.parse(readFileSync(docPath, 'utf8'));
    edit(doc);
    path = join(dir, 'doc.json');
    writeFileSync(path, JSON.stringify(doc));
  }
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', path, join(dir, 'doc')]);
  return { program: readFileSync(join(dir, 'doc.rules')), config: readFileSync(join(dir, 'doc.cfg')) };
}
// (switch 1 edits the drive's knobs when held: FIRMWARE-CHANGES 32)
const bandRig = compile(join(ROOT, 'dsl/examples/band-rig.json'), (doc) => {
  doc.controls[0].edit_knobs = [{ gear: 'drive', part: 'gain' }, { gear: 'drive', part: 'level' }];
});
const snapshots = compile(join(ROOT, 'dsl/examples/snapshot-groups.json'));

const module = hostModule();
const KINDS = ['pass', 'input', 'log', 'status', 'remote', 'config', 'boot', 'sync', 'fill', 'check'];

// A: the pedal, run one pass at a time so each can be checked as it happens.
class Recording extends HostCore {
  runFor({ untilNs = Infinity, maxWallMs = 1e9, stop = null } = {}) {
    const t0 = performance.now();
    while (!this.faulted && this.clock.nanos < untilNs && performance.now() - t0 < maxWallMs) {
      const now = this.clock.nanos;
      let to = Math.min(untilNs, now + 50e6);
      for (const p of this._pending) if (p.at < to) to = Math.max(p.at, now);
      const limitUs = Math.ceil(to / 1000);
      while (this.x.icap_step(limitUs)) {
        this._afterRun();
        this.onPass?.();
        if (this.faulted || (stop && stop())) return;
      }
      if (this._pending.length) {
        const at = this.clock.nanos;
        this._pending = this._pending.filter((p) => (at >= p.at ? (p.fn(), (this.lastInputNs = at), false) : true));
      }
      this._afterRun();
      if (stop && stop()) return;
    }
  }
}

const A = new Recording({ host: module, store: bandRig, lcdDirect: true });
const B = instantiateHost(module);
{
  const p = B.icap_buf(0);
  if (B.icap_mirror_boot(0) !== A.board.switches) throw new Error('B: another board');
}

const w = A.x.icap_lcd_w(), h = A.x.icap_lcd_h();
const fbOf = (x) => Buffer.from(x.memory.buffer, x.icap_fb_ptr(), w * h * 4);
const mirrorWhy = (x) => new TextDecoder().decode(new Uint8Array(x.memory.buffer, x.icap_mirror_why_ptr(), x.icap_mirror_why_len()));
const fault = (x) => (x.icap_fault_len() ? new TextDecoder().decode(new Uint8Array(x.memory.buffer, x.icap_fault_ptr(), x.icap_fault_len())) : null);

let passes = 0, failed = 0, diverged = null, scenario = '';
let streamBytes = 0, maxPass = 0, highBit = 0, starts = 0, gaps = 0;
let holdRing = false, wasHeld = false;   // (a scenario lets the ring fill: nobody takes it)
const scen = { bytes: 0, passes: 0, startNs: 0, maxPass: 0, kinds: null };

function feed() {
  // Everything in A's ring, a stream's start restarting B (as the editor at a new epoch).
  const x = A.x;
  let total = 0, ran = 0;
  if (holdRing) return { n: 0, ran: 0 };
  for (;;) {
    const n = x.icap_mirror_take(), epoch = x.icap_mirror_take_epoch();
    if (!n && !epoch) break;
    if (epoch) { B.icap_mirror_restart(); starts++; }
    if (!n) continue;
    const bytes = new Uint8Array(x.memory.buffer, x.icap_mirror_out_ptr(), n).slice();
    for (const b of bytes) if (b & 0x80) highBit++;
    // ICAP_MIRROR_SABOTAGE=1: one pass a millisecond off, once (the checks must catch it).
    if (process.env.ICAP_MIRROR_SABOTAGE && passes === 2000 && n === 1 && bytes[0] < 0x3f) bytes[0]++;
    streamBytes += n;
    scen.bytes += n;
    const p = B.icap_buf(n);
    new Uint8Array(B.memory.buffer, p, n).set(bytes);
    const r = B.icap_mirror_feed(n);
    if (r === -2) { gaps++; continue; }          // (the stream broke: A starts another)
    if (r < 0) throw new Error('B: ' + (fault(B) ?? mirrorWhy(B)));
    ran += r;
    total += n;
  }
  return { n: total, ran };
}

function checkPass() {
  passes++;
  scen.passes++;
  const { n, ran } = feed() || { n: 0, ran: 0 };
  scen.maxPass = Math.max(scen.maxPass, n);
  maxPass = Math.max(maxPass, n);
  const held = wasHeld;
  wasHeld = holdRing;
  if (justStarted() || held) return;        // (B starting, or catching up: from the next pass)
  if (diverged || holdRing || !B.icap_mirror_up() || A.x.icap_mirror_counts(4) !== 3) return;
  const why = [];
  if (ran !== 1) why.push(`B ran ${ran} passes`);
  if (A.x.icap_frame_sig() !== B.icap_frame_sig()) why.push('frame signature');
  if (A.x.icap_model_hash() !== B.icap_model_hash()) why.push('core1 state');
  // (Its framebuffer once LVGL has drawn the whole screen again after the stream's start:
  // both ends start their refresh period there, and until then the pedal's still shows its last.)
  if (A.clock.nanos - startedNs > 100e6 && fbOf(A.x).compare(fbOf(B)) !== 0) why.push('framebuffer');
  if (why.length) {
    diverged = { scenario, pass: passes, emuMs: A.emuMs(), why: why.join(', ') };
    const shot = (x, name) => { const l = new ST7789(w, h); l.fb.set(fbOf(x)); writeFileSync(join(outDir, name), l.toPNG()); };
    shot(A.x, 'diverged-A.png'); shot(B, 'diverged-B.png');
  }
}
let lastStarts = 0, startedNs = 0;
const justStarted = () => {
  const j = starts !== lastStarts;
  lastStarts = starts;
  if (j) startedNs = A.clock.nanos;
  return j;
};
A.onPass = checkPass;

const run = (ms) => A.runFor({ untilNs: A.clock.nanos + ms * 1e6, maxWallMs: 120_000 });
async function settle(promise, ms = 3000) {
  let done = false, err = null;
  promise.then(() => (done = true), (e) => { done = true; err = e; });
  const until = A.clock.nanos + ms * 1e6;
  while (!done && A.clock.nanos < until && !A.faulted) { run(4); await null; }
  if (A.faulted) throw new Error('A faulted: ' + A.faulted);
  if (err) throw err;
  if (!done) throw new Error('no answer');
}
const click = () => { A.encoderDown(); run(60); A.encoderUp(); run(150); };
const turn = (n) => { A.encoderTurn(Math.sign(n), Math.abs(n)); run(120); };
const tap = (i) => { A.switchDown(i); run(60); A.switchUp(i); run(150); };
const holdEnc = (ms = 1300) => { A.encoderDown(); run(ms); A.encoderUp(); run(300); };

const shot = (name) => { const l = new ST7789(w, h); l.fb.set(fbOf(B)); writeFileSync(join(outDir, 'mid-' + name + '.png'), l.toPNG()); };
const report = [];
async function step(name, body) {
  scenario = name;
  const kinds0 = KINDS.map((_, k) => A.x.icap_mirror_bytes_by(k));
  Object.assign(scen, { bytes: 0, passes: 0, startNs: A.clock.nanos, maxPass: 0 });
  await body();
  const secs = (A.clock.nanos - scen.startNs) / 1e9;
  const kinds = KINDS.map((k, i) => [k, A.x.icap_mirror_bytes_by(i) - kinds0[i]]).filter(([, v]) => v > 0);
  const row = { name, secs, passes: scen.passes, bytes: scen.bytes, perSec: scen.bytes / secs, maxPass: scen.maxPass,
                kinds: Object.fromEntries(kinds) };
  report.push(row);
  const ok = !diverged && !A.faulted && !fault(B);
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name.padEnd(34)} ${secs.toFixed(1).padStart(5)} s ${String(scen.passes).padStart(5)} passes `
    + `${String(scen.bytes).padStart(7)} B ${(scen.bytes / secs).toFixed(0).padStart(6)} B/s  max ${scen.maxPass} B/pass  `
    + kinds.map(([k, v]) => `${k} ${v}`).join(', '));
  const l = new ST7789(w, h); l.fb.set(fbOf(B));
  writeFileSync(join(outDir, name.replace(/\W+/g, '_') + '.png'), l.toPNG());
  if (diverged) { console.log('  diverged:', diverged); process.exitCode = 1; }
  if (A.faulted) console.log('  A faulted:', A.faulted);
  if (fault(B)) console.log('  B faulted:', fault(B));
}

const link = A.link;
await step('B joins mid-session (a menu, a full log)', async () => {
  run(1000);
  for (let k = 0; k < 150; k++) { A.sendMidi([0xB0 | (k % 3), 20 + (k % 30), k & 0x7f]); run(15); }
  holdEnc(); turn(1); click(); run(300);   // in a menu
  A.x.icap_mirror_want(1);                 // the editor asks
  run(1500);
  if (!B.icap_mirror_up()) throw new Error('B never took the stream\'s start');
  turn(1); holdEnc(); holdEnc(); run(500);  // back home
});
await step('a new start mid-menu', async () => {
  holdEnc(); turn(2); run(300);
  A.x.icap_mirror_want(2);                 // (its mirror lost its place: MIRROR_SUB 2)
  run(1000);
  turn(-1); holdEnc(); holdEnc(); run(500);
});
await step('the ring overflows: a gap, and a new start', async () => {
  holdRing = true;                          // nobody takes it...
  for (let k = 0; k < 400; k++) { A.sendMidi([0xB0, k & 0x7f, 1]); if (k % 4 === 0) A.encoderTurn(1, 1); run(10); }
  holdRing = false;                         // ...till now: the gap, then A's new stream
  run(2000);
  if (!gaps) throw new Error('no gap');
  holdEnc(); holdEnc(); run(500);
});
await step('idle', async () => { run(3000); });
await step('idle (home)', async () => { run(5000); });
await step('home: MIDI flood into the log', async () => {
  // 50 messages a second for 4 s, CCs and PCs on a few channels.
  for (let k = 0; k < 200; k++) {
    A.sendMidi(k % 5 === 0 ? [0xC0 | (k % 4), k & 0x7f] : [0xB0 | (k % 3), 20 + (k % 30), (k * 7) & 0x7f]);
    run(20);
  }
  run(500);
});
await step('home: switches (rules program)', async () => { for (const i of [0, 1, 2, 3, 1, 0]) tap(i); run(500); });
await step('hold to setup and back', async () => { holdEnc(); run(300); holdEnc(); run(500); });
await step('menus, a value edit', async () => {
  holdEnc();                  // setup
  turn(1); turn(1); click();  // into a menu (Display)
  click();                    // a value (Brightness): edit it
  turn(2); turn(-1); click(); // change it, done
  turn(1); turn(1); turn(-3);
  holdEnc(); holdEnc(); run(500);  // back out to home
});
await step('knob edit (hold a switch), blinking', async () => {
  A.switchDown(0); run(2300);   // edit_knobs hold_ms 2000
  A.switchUp(0); run(200);
  shot('knob-edit');
  tap(9); tap(9); shot('knob-edit-up'); run(1500);   // switch 10: the knob up (and blinking)
  tap(1); tap(8); run(1500);                         // the other knob, down
  run(10_500);                                       // 10 s without a press: it ends
});
await step('editor: MODE and SHOW', async () => {
  await settle(link.setMode('editing'));
  await settle(link.showScreen({ screen: 'control', kind: 'switch', index: 2 }));
  run(400);
  await settle(link.showScreen({ screen: 'display' }));
  run(400);
  await settle(link.releaseScreen(true));   // stay: the menus carry on from there
  run(300);
  turn(1); turn(1); run(300);
  await settle(link.showScreen({ screen: 'home' }));
  await settle(link.releaseScreen(false));
  await settle(link.setMode('playing'));
  run(500);
});
await step('brightness popup', async () => {
  // Rig > Encoder: Brightness, then turn it at home. (The editor shows Rig's
  // Palette; back is Rig, on its Palette row; Encoder is five rows on.)
  await settle(link.showScreen({ screen: 'palette' }));
  await settle(link.releaseScreen(true));
  run(300);
  holdEnc(); turn(5);
  shot('rig'); click(); turn(-1); click();         // (Encoder: Log -> Brightness)
  shot('rig-encoder');
  await settle(link.showScreen({ screen: 'home' }));
  await settle(link.releaseScreen(false));
  run(300);
  turn(-2); shot('brightness-popup'); run(400); turn(1); run(1800);   // the popup, and it going
});
await step('MIDI Teach: Sent timing', async () => {
  holdEnc(); click(); turn(1); click(); click();   // Setup > Rig > MIDI Teach > All gear
  shot('learn'); click(); shot('learn-sent'); run(1600);   // push: it sends, shows Sent, then the next one
  tap(7); run(400); tap(9); tap(7); run(1600);             // SEND, next, SEND (its footswitches)
  holdEnc(); holdEnc(); holdEnc(); holdEnc(); run(300);
  await settle(link.setMode('editing'));
  await settle(link.showScreen({ screen: 'learn', index: 2 }));
  await settle(link.sendMidi([[0xB0, 23, 127]], 'usb'));
  await settle(link.showScreen({ screen: 'learn', kind: 'sent', index: 2 }));
  run(2000);
  await settle(link.showScreen({ screen: 'home' }));
  await settle(link.releaseScreen(false));
  await settle(link.setMode('playing'));
  run(500);
});
await step('settings from the editor', async () => {
  await settle(link.writeSettings({ brightness: 40 }));
  run(800);
  await settle(link.writeSettings({ brightness: 80, show_battery: true }));
  run(800);
});
await step('a config upload mid-menu', async () => {
  holdEnc(); turn(1); click(); run(300);     // in a menu
  shot('before-upload');
  // Someone in the pedal's menus: the upload is turned away (busy, FIRMWARE-CHANGES 45)...
  const busy = await (async () => { const p = A.upload(snapshots); await settle(p, 10_000); return p; })();
  if ((await busy).ok) throw new Error('an upload mid-menu went in while the pedal was busy');
  // ...and taken once the menu has sat quiet, still open.
  run(3000);
  const r = await (async () => { const p = A.upload(snapshots); await settle(p, 10_000); return p; })();
  if (!(await r).ok) throw new Error('upload refused after the menu went quiet: ' + JSON.stringify(await r));
  run(1000);
  tap(1); tap(2); run(500);
});
await step('uploads: back, and again (fingerprint only)', async () => {
  holdEnc(); holdEnc(); run(3000);          // home, and the menus quiet (else an upload waits: busy)
  for (const config of [bandRig.config, snapshots.config, bandRig.config]) {
    const p = A.upload({ config });
    await settle(p, 10_000);
    const r = await p;
    if (!r.ok) throw new Error('an upload was refused: ' + JSON.stringify(r.replies.map((x) => x.cmd)));
    run(800);
  }
  holdEnc(); run(300);
});
await step('idle after it all', async () => { run(3000); });

const checked = B.icap_mirror_checked();
if (checked < 20) { failed++; console.log(`FAIL only ${checked} CHECKs compared`); }
const configErrors = B.icap_mirror_errors();
if (configErrors) { failed++; console.log(`FAIL ${configErrors} configs rebuilt with another fingerprint`); }
if (highBit) { failed++; console.log(`FAIL ${highBit} stream bytes with the top bit set`); }
const totalSecs = A.emuMs() / 1000;
console.log(`\n${passes} passes, ${streamBytes} B in ${totalSecs.toFixed(1)} s (${(streamBytes / totalSecs).toFixed(0)} B/s), `
  + `the biggest pass ${maxPass} B; ${starts} streams started, ${gaps} gaps, ${checked} CHECKs agreed, `
  + `SYNC ${A.x.icap_mirror_bytes_by(7)} B and preloads ${A.x.icap_mirror_bytes_by(8)} B all told; B's screens: ${outDir}`);
writeFileSync(join(outDir, 'report.json'), JSON.stringify(report, null, 1));
console.log(failed ? `${failed} FAILED` : 'all in lockstep');
process.exitCode = failed ? 1 : 0;
