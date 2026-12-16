// DFU-foundation experiment: does rp2040js emulate flash erase/program?
// Turn the encoder (rotary A/B IRQs -> brightness change -> config dirty), wait
// out the 2.5s auto-save debounce, and check whether the reserved config region
// (0x1FC000) actually gets written. Also validates the encoder rotary path.
import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { readFileSync, writeFileSync } from 'fs';
import { bootromB1 } from './vendor/bootrom.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const ENC_A = 2, ENC_B = 3, ENC_PUSH = 0, DC = 12, FS = 0x10000000;
const CFG_OFF = 0x1FC000;
const sim = new Simulator(); const mcu = sim.rp2040;
mcu.logger = new ConsoleLogger(LogLevel.Error); mcu.loadBootrom(bootromB1);
const buf = readFileSync('icaptain-sim.uf2');
for (let o = 0; o + 512 <= buf.length; o += 512) { if (buf.readUInt32LE(o) !== 0x0a324655) continue; mcu.flash.set(buf.subarray(o + 32, o + 32 + buf.readUInt32LE(o + 16)), buf.readUInt32LE(o + 12) - FS); }
mcu.gpio[ENC_A].setInputValue(true); mcu.gpio[ENC_B].setInputValue(true); mcu.gpio[ENC_PUSH].setInputValue(true);
mcu.core.PC = FS;

const lcd = new ST7789(240, 240);
mcu.spi[1].onTransmit = (v) => { lcd.push(mcu.gpio[DC].outputValue, v); mcu.spi[1].completeTransmit(0); };
mcu.pio[0].machines[0].writeFIFO = () => {}; // drain WS2812 (else hang)
const cyc = 1e9 / 125e6; let instrs = 0, faulted = null;
function runN(n) { const end = instrs + n; while (instrs < end) { try { if (mcu.core.waiting) { const na = sim.clock.nanosToNextAlarm; sim.clock.tick(Number.isFinite(na) ? na : 1000); } else { const c = mcu.core.executeInstruction(); sim.clock.tick(c * cyc); } } catch (e) { faulted = e.message; return false; } instrs++; } return true; }
const regionHex = () => Buffer.from(mcu.flash.slice(CFG_OFF, CFG_OFF + 24)).toString('hex');
const nonBlack = () => { let n = 0; const d = lcd.fb; for (let i = 0; i < d.length; i += 4) if (d[i] > 8 || d[i + 1] > 8 || d[i + 2] > 8) n++; return n; };
function turn(dir, steps) { const seq = dir > 0 ? [1, 0, 2, 3] : [2, 0, 1, 3]; for (let s = 0; s < steps; s++) for (const ph of seq) { mcu.gpio[ENC_A].setInputValue(!!(ph & 2)); mcu.gpio[ENC_B].setInputValue(!!(ph & 1)); runN(400_000); } }

for (let i = 0; i < 40 && instrs - 0 < 1; i++) { runN(1_000_000); if (lcd.pixelsWritten > 57600) break; }
runN(10_000_000);
const region0 = regionHex();
const nb0 = nonBlack();
writeFileSync('flash_home.png', lcd.toPNG());

turn(+1, 4);                 // brightness up a few steps
runN(4_000_000);
const nbTurn = nonBlack();
writeFileSync('flash_turned.png', lcd.toPNG());

// Let the 2.5s config-save debounce elapse + the flash write run.
for (let i = 0; i < 8; i++) runN(40_000_000);
const region1 = regionHex();

console.log(JSON.stringify({
  fault: faulted, instrs, emuMs: sim.clock.micros / 1000 | 0,
  turn_changed_screen: Math.abs(nbTurn - nb0) > 50,
  region_before: region0,
  region_after: region1,
  flash_write_happened: region0 !== region1,
}, null, 2));
for (const pio of mcu.pio) pio.stop();   // rp2040js runs an enabled PIO on timers of its own
exitWhenIdle(0);
