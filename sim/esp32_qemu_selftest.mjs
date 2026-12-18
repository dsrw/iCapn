// The ESP32-S3 firmware (ESP32-S3.md), its real Xtensa binary, booted on
// Espressif's QEMU, and the editor's own pedal code (web/editor/app/pedal.js,
// connect.nim's uploads) talking to it: who's there (INFO says another chip's
// firmware, which the editor takes as it is), its board, a rig uploaded and
// read back, a press sent as INPUT coming back on the stream with its light
// and its MIDI, then QEMU restarted on the same flash: the rig is still there
// (NVS); then firmware updates as the editor sends them (an image for another
// chip refused, the app itself taken into the other OTA slot and booted on
// trial, a damaged one refused at COMMIT), and the slot kept across a restart. QEMU has no USB or Bluetooth: the image built with ICAP_QEMU=1 has its
// "USB" MIDI on UART1, which QEMU puts on a TCP socket; everything above the
// transport is the firmware's own code.
//   ICAP_QEMU=1 ./build_esp32.sh             (esp32/build/qemu-s3_devkitc/flash-s3_devkitc.bin)
//   node sim/esp32_qemu_selftest.mjs
// QEMU: ICAP_QEMU_BIN, else the one ESP-IDF's idf_tools.py installs under
// ~/.espressif/tools/qemu-xtensa (ESP32-S3.md, "Setting up"). The flash image:
// ICAP_QEMU_FLASH. It's copied: the build's own isn't written.
import { readFileSync, copyFileSync, existsSync, readdirSync, mkdtempSync, rmSync, mkdirSync } from 'node:fs';
import { execFileSync, spawn } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { tmpdir, homedir } from 'node:os';
import { fileURLToPath } from 'node:url';
import net from 'node:net';
import * as IcapLink from './pedal-link.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const require = createRequire(import.meta.url);

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
const sleep = (ms) => new Promise((res) => setTimeout(res, ms));
async function until(cond, ms) {
  const end = Date.now() + ms;
  while (!cond() && Date.now() < end) await sleep(20);
  return cond();
}

function findQemu() {
  if (process.env.ICAP_QEMU_BIN) return process.env.ICAP_QEMU_BIN;
  const base = join(homedir(), '.espressif/tools/qemu-xtensa');
  if (!existsSync(base)) return null;
  for (const v of readdirSync(base).sort().reverse()) {
    const p = join(base, v, 'qemu/bin/qemu-system-xtensa');
    if (existsSync(p)) return p;
  }
  return null;
}
const QEMU = findQemu();
const FLASH = process.env.ICAP_QEMU_FLASH ?? join(ROOT, 'esp32/build/qemu-s3_devkitc/flash-s3_devkitc.bin');
const APP = join(dirname(FLASH), 'icaptain_esp32.bin');       // the app alone: what an update sends

// ---- the editor's side of connecting, compiled to JS (as connect_selftest.mjs) ---------
function editorSide() {
  mkdirSync(join(ROOT, 'build'), { recursive: true });
  const bridge = join(ROOT, 'build/connect_bridge.js');
  execFileSync('nim', ['js', '-d:nodejs', '-d:release', '--hints:off', '--warnings:off', `-o:${bridge}`,
                       join(HERE, 'connect_bridge.nim')], { stdio: ['ignore', 'ignore', 'inherit'] });
  require(bridge);
  return {
    upload: (doc) => JSON.parse(globalThis.icapConnect.upload(JSON.stringify(doc))),
    fromPedal: (blob) => JSON.parse(globalThis.icapConnect.fromPedal(JSON.stringify(Array.from(blob)))),
  };
}

// ---- QEMU ---------------------------------------------------------------------------
const freePort = () => new Promise((res, rej) => {
  const s = net.createServer();
  s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => res(p)); });
  s.on('error', rej);
});

// Boot the image; resolves once the firmware says its board, with
// {port, log(), stop()}.
async function boot(flash) {
  const port = await freePort();
  const consoleLog = join(dirname(flash), `console-${port}.log`);
  const q = spawn(QEMU, ['-machine', 'esp32s3', '-display', 'none', '-monitor', 'none',
    '-drive', `file=${flash},if=mtd,format=raw`,
    '-serial', `file:${consoleLog}`,                                     // UART0: the console
    '-serial', `tcp:127.0.0.1:${port},server=on,wait=off`],             // UART1: the MIDI
    { stdio: ['ignore', 'pipe', 'pipe'] });
  let err = '';
  q.stdout.on('data', (d) => { err += d; });
  q.stderr.on('data', (d) => { err += d; });
  const log = () => { try { return readFileSync(consoleLog, 'utf8') + err; } catch { return err; } };
  let exited = false;
  const gone = new Promise((res) => q.on('exit', () => { exited = true; res(); }));
  const up = await until(() => /iCap'n: /.test(log()) || exited, 60_000);
  const stop = async () => { if (!exited) { q.kill('SIGTERM'); await Promise.race([gone, sleep(3000)]); if (!exited) q.kill('SIGKILL'); } await gone; };
  if (!up || exited) { await stop(); throw new Error(`QEMU didn't boot the firmware:\n${log().slice(-2000)}`); }
  return { port, log, stop };
}

// A fake Web MIDI whose one port pair is the TCP socket (UART1), its bytes cut
// into SysEx messages as the browser would.
async function midiOver(port) {
  const sock = net.connect(port, '127.0.0.1');
  await new Promise((res, rej) => { sock.once('connect', res); sock.once('error', rej); });
  const name = "iCap'n MIDI Controller";
  const inp = { type: 'input', name, id: 'in-0', state: 'connected', onmidimessage: null };
  const out = { type: 'output', name, id: 'out-0', state: 'connected', send: (b) => sock.write(Buffer.from(b)) };
  let cur = null;
  const midi = [];          // what's not SysEx (the pedal's MIDI out)
  sock.on('data', (d) => {
    for (const b of d) {
      if (b === 0xf0) cur = [b];
      else if (cur) { cur.push(b); if (b === 0xf7) { inp.onmidimessage?.({ data: Uint8Array.from(cur) }); cur = null; } }
      else midi.push(b);
    }
  });
  const access = { inputs: new Map([[inp.id, inp]]), outputs: new Map([[out.id, out]]), onstatechange: null };
  return { access, midi, close: () => new Promise((res) => { sock.end(); sock.destroy(); res(); }) };
}

async function connect(port, extra = {}) {
  const Pedal = require('../web/editor/app/pedal.js');
  const m = await midiOver(port);
  const states = [];
  const pedal = await Pedal.connect({ env: { navigator: { requestMIDIAccess: async () => m.access }, isSecureContext: true },
    IcapLink, leaseS: 0, timeoutMs: 5000, remember: false, onState: (s) => states.push(s),
    // The editor carries an RP2040 firmware (another build): the ESP32-S3's isn't compared with it.
    firmware: { version: '0.1.0', build: 'deadbeef', slots: [], image: () => null }, ...extra });
  return { pedal, states, m };
}

async function run() {
  const C = editorSide();
  const dir = mkdtempSync(join(tmpdir(), 'icap-qemu-'));
  const flash = join(dir, 'flash.bin');
  copyFileSync(FLASH, flash);
  let q = null, conn = null;
  try {
    // ---- first boot: a blank pedal ----
    let t0 = Date.now();
    q = await boot(flash);
    console.log(`-- booted in ${Date.now() - t0} ms (UART1 on ${q.port})`);
    check('the firmware says its board on the console', /iCap'n: iCap'n DIY ESP32-S3 DevKitC-1/.test(q.log()));
    conn = await connect(q.port);
    const { pedal, states } = conn;
    const fw = pedal.info.firmware;
    check('connects (not held as another firmware to update)', pedal.connected && states.join() === 'connected',
          JSON.stringify({ states, fw }));
    check('INFO: another chip\'s firmware, which updates itself over SysEx', fw.foreign === true && fw.canUpdate === true &&
          fw.name === "iCap'n ESP32-S3" && /^[0-9a-f]{8}$/.test(fw.build) && fw.build !== '00000000', JSON.stringify(fw));
    check('...protocol 14, 1 KB chunks, several in flight', pedal.info.protocol === 14 && pedal.info.chunk === 1024 &&
          pedal.info.window > 1, JSON.stringify(pedal.info));
    const b = pedal.board;
    check('its board: 10 switches, no screen, BLE MIDI', b?.name === "iCap'n DIY ESP32-S3 DevKitC-1" &&
          b.switches.length === 10 && b.display.present === false && b.radio === true && b.radio_kind === 'ble' &&
          b.leds.pin === 21, JSON.stringify(b));
    check('no screen, no mirror', pedal.hasScreen === false);

    // ---- a rig ----
    const doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
    doc.editor = { id: 'rig-q' };
    const up = C.upload(doc);
    check('the editor makes an upload', up.error === '' && up.program.length > 0, up.error);
    t0 = Date.now();
    const r = await pedal.upload({ program: Uint8Array.from(up.program), config: Uint8Array.from(up.config) });
    check(`uploaded (config ${up.config.length} B, program ${up.program.length} B, ${Date.now() - t0} ms)`, r.ok, JSON.stringify(r).slice(0, 300));
    check('the pedal\'s rig is the editor\'s', pedal.info.rig.id === 'rig-q' && pedal.info.rig.fingerprint === up.fingerprint &&
          !pedal.info.rig.edited, JSON.stringify(pedal.info.rig) + ' ' + up.fingerprint);
    const cfg = await pedal._raw.readConfig();       // (the PedalLink under the editor's Pedal)
    const prog = await pedal._raw.readRules();
    // (the live config, as the pedal serializes it: the rig's, as the editor reads a pedal's)
    const back = C.fromPedal(cfg);
    check('read back: the config, the editor\'s rig', back.error === '' && back.doc.editor?.id === 'rig-q' &&
          back.doc.name === doc.name, back.error);
    check('read back: the program', Buffer.from(prog).equals(Buffer.from(up.program)), `${prog.length} vs ${up.program.length}`);

    // ---- the stream: a press from the editor ----
    // (the editor's Pedal is subscribed from connecting; this listens in)
    const events = [];
    const listen = (e) => events.push(e);
    await pedal.link.subscribe(listen);
    check('its lights, from the stream', pedal.getLeds().length === 10, JSON.stringify(pedal.getLeds()));
    conn.m.midi.length = 0;
    await pedal.link.press(3);
    await sleep(80);
    await pedal.link.release(3);
    await until(() => events.some((e) => e.type === 'led' && e.index === 3) && events.some((e) => e.type === 'midi'), 3000);
    check('a press: the switch comes back', events.some((e) => e.type === 'switch' && e.index === 3 && e.down && e.driven), JSON.stringify(events));
    check('...its light', events.some((e) => e.type === 'led' && e.index === 3), JSON.stringify(events));
    const out = events.filter((e) => e.type === 'midi' && e.dir === 'out');
    check('...and its MIDI, out over "USB" (UART1 here)', out.length > 0 && out.some((e) => e.ports.includes('usb')) &&
          conn.m.midi.length >= 3, JSON.stringify(out) + ' ' + JSON.stringify(conn.m.midi));
    await pedal.link.unsubscribe(listen);

    // ---- settings ----
    await pedal.link.writeSettings({ brightness: 40 });
    const s = await pedal.link.readSettings();
    check('settings: written and read back', s.brightness === 40, JSON.stringify(s));

    // The config saves 2.5 s after a change (core.nim's tick); the rules on COMMIT.
    await sleep(4000);
    await pedal.close();
    await conn.m.close();
    conn = null;
    await q.stop();
    q = null;

    // ---- again, on the same flash: the rig's still there ----
    q = await boot(flash);
    conn = await connect(q.port);
    const i2 = conn.pedal.info;
    check('after a restart: the same rig (NVS)', i2.rig.id === 'rig-q' && i2.rig.fingerprint === up.fingerprint &&
          i2.rules.length === up.program.length && !i2.rulesBroken, JSON.stringify(i2.rig) + ' ' + JSON.stringify(i2.rules));
    const s2 = await conn.pedal.link.readSettings();
    check('...and the settings', s2.brightness === 40, JSON.stringify(s2));

    // ---- a firmware update over SysEx, as the editor sends one (pedal.js update) ----
    const p2 = conn.pedal;
    const log = () => {};
    check('INFO: it can update (from slot 0)', p2.info.firmware.canUpdate === true && p2.info.firmware.slot === 0 &&
          !p2.info.firmware.trial, JSON.stringify(p2.info.firmware));
    const notOurs = readFileSync(FLASH).subarray(0, 4096);              // the bootloader: not an app image
    notOurs[0] = 0x12;
    let u = await p2.update({ image: Uint8Array.from(notOurs), log, timeoutMs: 30_000 });
    check('an image that isn\'t an ESP32-S3 app: refused, nothing changed', !u.ok && p2.connected &&
          (await p2.link.readInfo()).firmware.slot === 0, JSON.stringify(u));
    const app = readFileSync(APP);
    t0 = Date.now();
    u = await p2.update({ image: Uint8Array.from(app), log, timeoutMs: 60_000 });
    check(`updated: ${app.length} B in ${Date.now() - t0} ms, restarted into slot 1, on trial`, u.ok && p2.connected &&
          p2.info.firmware.slot === 1 && p2.info.firmware.trial === true, JSON.stringify({ u, fw: p2.info.firmware }));
    const i3 = await p2.link.readInfo();
    check('...which a HELLO confirms', i3.firmware.slot === 1 && i3.firmware.trial === false, JSON.stringify(i3.firmware));
    check('...the rig as it was', i3.rig.id === 'rig-q' && i3.rig.fingerprint === up.fingerprint, JSON.stringify(i3.rig));
    check('the console: the update, the boot on trial, confirmed', /a new firmware in ota_1/.test(q.log()) &&
          /this firmware is confirmed/.test(q.log()), q.log().slice(-1500));
    // Damaged on the way in a way the CRC can't see (BEGIN's CRC is of what's sent):
    // ESP-IDF's own check of the image in flash refuses it at COMMIT.
    const bad = Uint8Array.from(app);
    bad[Math.floor(bad.length / 2)] ^= 0x40;
    u = await p2.update({ image: bad, log, timeoutMs: 60_000 });
    const i4 = await p2.link.readInfo();
    check('a damaged image: refused at COMMIT, still on slot 1', !u.ok && i4.firmware.slot === 1 && !i4.firmware.trial,
          JSON.stringify({ u, fw: i4.firmware }));

    await p2.close();
    await conn.m.close();
    conn = null;
    await q.stop();
    q = null;
    q = await boot(flash);
    conn = await connect(q.port);
    const i5 = conn.pedal.info;
    check('powered off and on: slot 1 still, the rig too', i5.firmware.slot === 1 && !i5.firmware.trial &&
          i5.rig.id === 'rig-q', JSON.stringify({ fw: i5.firmware, rig: i5.rig }));
  } finally {
    await conn?.pedal?.close().catch(() => {});
    await conn?.m?.close();
    await q?.stop();
    rmSync(dir, { recursive: true, force: true });
  }
}

if (!QEMU || !existsSync(FLASH)) {
  console.log(`FAIL needs ${!QEMU ? 'qemu-system-xtensa (ESP32-S3.md)' : FLASH + ' (ICAP_QEMU=1 ./build_esp32.sh)'}`);
  exitWhenIdle(1);
} else {
  run().catch((e) => { failed++; console.log('FAIL', e.stack ?? e); }).finally(() => {
    console.log(failed ? `${failed} FAILED` : 'all ok');
    exitWhenIdle(failed ? 1 : 0);
  });
}
