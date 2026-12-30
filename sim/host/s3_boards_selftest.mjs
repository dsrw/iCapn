// The ESP32-S3 boards (ESP32-S3.md, src/icaptain/boards.nim) on the host
// engine: the firmware's own code over hal_host, as it runs on any board, with
// each S3 board's descriptor. Boots each, then: its board as the editor reads
// it (headless, BLE MIDI as the wireless port), the first-run rig's lights, a
// footswitch's press lighting it or sending its MIDI, and settings written over
// SysEx kept across a restart; and given a screen ('+screen', the editor's). (The ESP32-S3's own binary runs on QEMU:
// sim/esp32_qemu_selftest.mjs.)
//   node sim/host/s3_boards_selftest.mjs         (needs ../build/host.wasm: sim/host/build.sh)
import { hostModule } from '../engine.mjs';
import { HostCore } from './host-core.mjs';
import { exitWhenIdle } from '../exit-when-idle.mjs';

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

function boot(board, store, lcdDirect = false) {
  const core = new HostCore({ host: hostModule(), board, store, lcdDirect, onLeds: () => {} });
  core.runFor({ untilNs: 3000e6 });
  return core;
}
const run = (core, ms) => { core.runFor({ untilNs: core.clock.nanos + ms * 1e6 }); core._readMidi(); };

async function settle(core, p, ms = 3000) {
  let done = false, out;
  p.then((v) => { done = true; out = v; }, (e) => { done = true; out = e; });
  for (let t = 0; !done && t < ms; t += 10) { run(core, 10); await new Promise((r) => setImmediate(r)); }
  return out;
}

const BOARDS = [
  { key: 's3_devkitc', name: "iCap'n DIY ESP32-S3 DevKitC-1", switches: 10, pedals: 2, ledPin: 21 },
  { key: 's3_supermini', name: "iCap'n DIY ESP32-S3 SuperMini", switches: 6, pedals: 0, ledPin: 13 },
];

for (const want of BOARDS) {
  console.log(`-- ${want.key}`);
  let core = boot(want.key);
  check('boots on its board', core.board.name === want.name && core.board.switches === want.switches &&
        core.board.pedals === want.pedals && !core.board.display.present, JSON.stringify(core.board));
  const b = await settle(core, core.link.readBoard());
  check('its board, as the editor reads it: BLE MIDI, no screen', b.name === want.name && b.radio === true &&
        b.radio_kind === 'ble' && b.display.present === false && b.leds.pin === want.ledPin, JSON.stringify(b));
  const info = await settle(core, core.link.readInfo());
  check('INFO: the host engine (build 0), not another chip\'s', info.firmware.build === '00000000' && !info.firmware.foreign,
        JSON.stringify(info.firmware));
  run(core, 200);
  check('the first-run rig lights its switches', core.leds.length === want.switches && core.leds.some((c) => c !== 0),
        JSON.stringify(core.leds));

  // A press: its light, its MIDI.
  core.takeMidi();
  const before = core.leds.slice();
  core.switchDown(0); run(core, 80); core.switchUp(0); run(core, 200);
  const midi = core.takeMidi();
  check('a press lights it or sends MIDI', midi.length > 0 || core.leds.some((c, i) => c !== before[i]),
        JSON.stringify({ midi, before, after: core.leds }));

  // Settings over SysEx, kept (the store: hal_host's flash).
  const settings = await settle(core, core.link.readSettings());
  const w = await settle(core, core.link.writeSettings({ brightness: 33 }));
  check('settings written over SysEx', !(w instanceof Error) && settings && typeof settings.brightness === 'number',
        String(w));
  run(core, 4000);                               // (saved 2.5 s after a change)
  const store = core.store();
  core = boot(want.key, store);
  const s2 = await settle(core, core.link.readSettings());
  check('...kept across a restart', s2?.brightness === 33, JSON.stringify(s2));
}

// A board of one's own, described as the editor describes it (device.nim's device_json): booted as that
// board (board_io's board_from_description), not as the STD10.
{
  console.log('-- described');
  const desc = { name: 'My pedal', switches: 7, rows: [[0, 1, 2], [3, 4, 5, 6]], leds: 1, expression: 1, encoder: true,
                 label_chars: 0, battery: false };
  const core = boot(JSON.stringify(desc));
  check('a described board boots as itself: its name, 7 switches, 1 jack, no screen', core.board.name === 'My pedal' &&
        core.board.switches === 7 && core.board.pedals === 1 && !core.board.display.present, JSON.stringify(core.board));
  const b = await settle(core, core.link.readBoard());
  check('...and reports it: its rows, the encoder, no battery', JSON.stringify(b.rows) === JSON.stringify(desc.rows) &&
        b.encoder.present === true && b.battery_adc < 0, JSON.stringify(b));
  run(core, 200);
  check('...its switches lit by the first-run rig', core.leds.length === 7, JSON.stringify(core.leds));
  const screen = boot(JSON.stringify({ ...desc, label_chars: 4, battery: true }));
  check('...with label_chars, a screen; with a battery, its pin', screen.board.display.present, JSON.stringify(screen.board));
}

// "+screen": a board with no screen given the STD10's, as the editor draws a headless board's (its MIDI
// log and menus: ADVANCED-EDITOR.md, "Layout"); the rest of the board its own.
{
  console.log('-- +screen');
  const core = boot('s3_supermini+screen', undefined, true);
  check('the SuperMini given a screen: still itself (6 switches, its name), 240 x 240', core.board.name === "iCap'n DIY ESP32-S3 SuperMini" &&
        core.board.switches === 6 && core.board.display.present && core.board.display.width === 240 && core.board.display.height === 240,
        JSON.stringify(core.board));
  const px = core.lcdFrame();
  check('...it draws', !!px && px.some((v, i) => i % 4 !== 3 && v !== 0), px ? `${px.length} bytes` : 'no frame');
  const b = await settle(core, core.link.readBoard());
  check('...BLE MIDI still its wireless port', b.radio_kind === 'ble', JSON.stringify(b));
  const own = boot(JSON.stringify({ name: 'My pedal', switches: 3, label_chars: 0 }) + '+screen');
  check('...a described board too', own.board.name === 'My pedal' && own.board.switches === 3 && own.board.display.present, JSON.stringify(own.board));
  const std = boot('std10+screen');
  check('...one with a screen keeps its own', std.board.display.present && /STD10/.test(std.board.name), JSON.stringify(std.board));
}

console.log(failed ? `${failed} FAILED` : 'all ok');
exitWhenIdle(failed ? 1 : 0);
