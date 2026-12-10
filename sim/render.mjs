// Headless render: boot the sim uf2 in rp2040js, decode the ST7789 SPI stream
// into a framebuffer, run until the UI paint settles, write a PNG, and report
// the WS2812 LED colors. This is the "see the screen" tool.
//
//   node render.mjs [uf2] [outPng] [--swap] [--maxInstr N] [--wall S]

import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { readFileSync, writeFileSync } from 'fs';
import { bootromB1 } from './vendor/bootrom.mjs';
import { ST7789 } from './st7789.mjs';

const args = process.argv.slice(2);
const flag = (n, d) => { const i = args.indexOf(n); return i >= 0 ? args[i + 1] : d; };
const has = (n) => args.includes(n);
const pos = args.filter(a => !a.startsWith('--') && args[args.indexOf(a) - 1]?.startsWith('--') !== true);
const UF2 = pos[0] ?? 'icaptain-sim.uf2';
const OUT = pos[1] ?? 'screen.png';
const MAX_INSTR = Number(flag('--maxInstr', 160_000_000));
const WALL_S = Number(flag('--wall', 40));

const FLASH_START = 0x10000000;
const DC = 12;

function loadUF2(path, mcu) {
  const buf = readFileSync(path);
  for (let o = 0; o + 512 <= buf.length; o += 512) {
    if (buf.readUInt32LE(o) !== 0x0a324655 || buf.readUInt32LE(o + 4) !== 0x9e5d5157) continue;
    const addr = buf.readUInt32LE(o + 12), size = buf.readUInt32LE(o + 16);
    mcu.flash.set(buf.subarray(o + 32, o + 32 + size), addr - FLASH_START);
  }
}

const sim = new Simulator();
const mcu = sim.rp2040;
mcu.logger = new ConsoleLogger(LogLevel.Error); // silence the per-SEV spam
mcu.loadBootrom(bootromB1);
loadUF2(UF2, mcu);

const lcd = new ST7789(240, 240);
lcd.swap = has('--swap');
let ramwrBytes = 0, lastSpiInstr = 0;
mcu.spi[1].onTransmit = (v) => {
  const isData = mcu.gpio[DC].outputValue;
  lcd.push(isData, v);
  if (isData && lcd.cmd === 0x2c) ramwrBytes++;
  lastSpiInstr = instrs;
  mcu.spi[1].completeTransmit(0);
};

// WS2812 (PIO0 SM0). Keep the FIFO empty so put_blocking never stalls.
const leds = [];
mcu.pio[0].machines[0].writeFIFO = (v) => { leds.push((v >>> 8) & 0xffffff); };

mcu.core.PC = FLASH_START;
const cycleNanos = 1e9 / 125_000_000;
const t0 = Date.now();
let instrs = 0, faulted = null;
const FRAME_BYTES = 240 * 240 * 2;
outer:
while (instrs < MAX_INSTR && Date.now() - t0 < WALL_S * 1000) {
  for (let i = 0; i < 1_000_000; i++) {
    try {
      if (mcu.core.waiting) sim.clock.tick(sim.clock.nanosToNextAlarm);
      else { const c = mcu.core.executeInstruction(); sim.clock.tick(c * cycleNanos); }
    } catch (e) { faulted = e; break outer; }
    instrs++;
  }
  // Stop once the paint has settled: past the initial full-screen clear, and no
  // SPI activity for a while (the UI has finished its first full render).
  if (ramwrBytes > FRAME_BYTES * 1.2 && instrs - lastSpiInstr > 6_000_000) break;
}

if (lcd.pixelsWritten > 0) writeFileSync(OUT, lcd.toPNG());

// Map the final LED round onto switches. STD10 = 10 switches; per_switch pixels
// are identical in v1, so stride-sample. Report the last 10 distinct-position.
const perGuess = leds.length >= 10 ? Math.max(1, Math.round(leds.length % 30 === 0 ? 3 : 1)) : 1;
const hex = (c) => { const g = (c >> 16) & 0xff, r = (c >> 8) & 0xff, b = c & 0xff; return '#' + ((r << 16) | (g << 8) | b).toString(16).padStart(6, '0'); };
const lastRound = leds.slice(-10 * perGuess).filter((_, i) => i % perGuess === 0).slice(0, 10).map(hex);

console.log(JSON.stringify({
  ok: !faulted, fault: faulted?.message ?? null,
  instrs, emuMs: +(sim.clock.micros / 1000).toFixed(1), wallMs: Date.now() - t0,
  pc: '0x' + mcu.core.PC.toString(16),
  ramwrBytes, approxFullFrames: +(ramwrBytes / FRAME_BYTES).toFixed(2),
  pixelsWritten: lcd.pixelsWritten, madctl: '0x' + lcd.madctl.toString(16), colmod: '0x' + lcd.colmod.toString(16),
  ledWrites: leds.length, ledsPerSwitchGuess: perGuess, lastRound,
  wrotePng: lcd.pixelsWritten > 0 ? OUT : null,
}, null, 2));
process.exit(0);
