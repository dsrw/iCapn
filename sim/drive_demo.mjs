// Drive demo using render.mjs's proven instruction-stepped loop: boot to a
// settled UI, then inject a switch press and an encoder hold, capturing a PNG
// at each stage.
import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { readFileSync, writeFileSync } from 'fs';
import { bootromB1 } from './vendor/bootrom.mjs';
import { ST7789 } from './st7789.mjs';

const SWITCH_PINS = [1, 25, 24, 23, 20, 9, 10, 11, 18, 19];
const ENC_A = 2, ENC_B = 3, ENC_PUSH = 0, DC = 12, FS = 0x10000000;
const sim = new Simulator(); const mcu = sim.rp2040;
mcu.logger = new ConsoleLogger(LogLevel.Error); mcu.loadBootrom(bootromB1);
const buf = readFileSync('icaptain-sim.uf2');
for (let o = 0; o + 512 <= buf.length; o += 512) { if (buf.readUInt32LE(o) !== 0x0a324655) continue; mcu.flash.set(buf.subarray(o + 32, o + 32 + buf.readUInt32LE(o + 16)), buf.readUInt32LE(o + 12) - FS); }
for (const p of SWITCH_PINS) mcu.gpio[p].setInputValue(true);
mcu.gpio[ENC_A].setInputValue(true); mcu.gpio[ENC_B].setInputValue(true); mcu.gpio[ENC_PUSH].setInputValue(true);
mcu.core.PC = FS;

const lcd = new ST7789(240, 240);
let spiInstr = 0;
mcu.spi[1].onTransmit = (v) => { lcd.push(mcu.gpio[DC].outputValue, v); spiInstr = instrs; mcu.spi[1].completeTransmit(0); };
// REQUIRED: drain the WS2812 TX FIFO or pio_sm_put_blocking hangs the firmware.
const leds = []; mcu.pio[0].machines[0].writeFIFO = (w) => { leds.push((w >>> 8) & 0xffffff); };
const cyc = 1e9 / 125e6; let instrs = 0;
// Instruction-stepped run (render.mjs style). Optionally stop when SPI goes
// idle for `idle` instrs after `minBytes` of drawing.
function runN(maxInstr) { const end = instrs + maxInstr; while (instrs < end) { if (mcu.core.waiting) { const na = sim.clock.nanosToNextAlarm; sim.clock.tick(Number.isFinite(na) ? na : 1000); } else { const c = mcu.core.executeInstruction(); sim.clock.tick(c * cyc); } instrs++; } }
function settle() { let last = -1; for (let i = 0; i < 60; i++) { runN(1_000_000); if (instrs - spiInstr > 4_000_000 && lcd.pixelsWritten > 57600) break; } }

settle();
writeFileSync('d_home.png', lcd.toPNG());
const homePix = lcd.pixelsWritten;

// Press & release SW1 (VERB)
mcu.gpio[SWITCH_PINS[0]].setInputValue(false); runN(3_000_000);
mcu.gpio[SWITCH_PINS[0]].setInputValue(true); runN(3_000_000);
writeFileSync('d_sw1.png', lcd.toPNG());

// Hold encoder; capture frames during the hold to watch for the ring + setup.
const emu0 = sim.clock.micros;
mcu.gpio[ENC_PUSH].setInputValue(false);
for (let k = 1; k <= 6; k++) { runN(40_000_000); writeFileSync(`d_hold${k}.png`, lcd.toPNG()); }
const emuHold = (sim.clock.micros - emu0) / 1000;
mcu.gpio[ENC_PUSH].setInputValue(true); runN(4_000_000);
writeFileSync('d_setup.png', lcd.toPNG());

console.log(JSON.stringify({ instrs, emuMsTotal: +(sim.clock.micros / 1000).toFixed(0), emuMsDuringHold: +emuHold.toFixed(0), homePix }, null, 2));
process.exit(0);
