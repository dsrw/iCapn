// Validate the real browser driver (sim-entry.mjs) under Node with a fake
// ImageData — proves boot, LED capture, and emulated-time input scheduling.
import { readFileSync } from 'node:fs';
import { IcapSim } from './sim-entry.mjs';
import { nemuModule, hostModule } from '../engine.mjs';
import { exitWhenIdle } from '../exit-when-idle.mjs';

const imageData = { data: new Uint8ClampedArray(240 * 240 * 4) };
let lastLeds = [];
// ICAP_SIM_DUAL=1/0 picks the cores (else the page's default)
const dual = process.env.ICAP_SIM_DUAL ? process.env.ICAP_SIM_DUAL !== '0' : undefined;
// ICAP_SIM_ENGINE=host runs it on the host engine (else the page's default)
const engine = process.env.ICAP_SIM_ENGINE === 'host' ? 'host' : undefined;
// (Unbundled, it fetches nothing: the engines from ../build, the firmware from ../icaptain-sim.uf2.)
const files = engine === 'host' ? { host: hostModule() }
  : { nemu: nemuModule(), uf2: readFileSync(new URL('../icaptain-sim.uf2', import.meta.url)) };
const sim = new IcapSim({ imageData, onLeds: (l) => { lastLeds = l; }, dual, engine, ...files });

// (sim.lcd.dirty copies a changed frame into imageData, as the page's paint does)
const nonBlack = () => { sim.lcd.dirty; let n = 0; const d = imageData.data; for (let i = 0; i < d.length; i += 4) if (d[i] > 8 || d[i + 1] > 8 || d[i + 2] > 8) n++; return n; };
const runUntil = (emuMsTarget) => { const t = sim.emuUs() + emuMsTarget * 1000; let guard = 0; while (sim.emuUs() < t && guard++ < 4000) sim.step(60); };

runUntil(1000);                       // boot + settle
const bootNB = nonBlack();
const bootLeds = sim.getLeds();

sim.tapSwitch(0);                      // press VERB
runUntil(600);
const afterTap = nonBlack();

sim.encoderDown();                     // literal hold -> setup menu
runUntil(1500);
sim.encoderUp();
runUntil(1000);
const afterHold = nonBlack();

console.log(JSON.stringify({
  ...sim.stats(),
  boot_nonBlack: bootNB, boot_rendered: bootNB > 1000,
  boot_leds: bootLeds,
  afterTap_nonBlack: afterTap,
  afterHold_nonBlack: afterHold,
  load: sim.takeLoad(),
  hold_changed_screen: Math.abs(afterHold - afterTap) > 500 || afterHold !== bootNB,
}, null, 2));
exitWhenIdle(0);
