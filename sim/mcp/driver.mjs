// Headless iCap'n sim driver (MCP server, scripts): the shared core (../core.mjs)
// + a PNG-rendering ST7789 decoder + "act, then run until the screen settles".
// One instance is kept warm by the server across tool calls; `reload()` re-reads
// the uf2 (after a firmware rebuild) and cold-boots.
//
// Settling is judged in EMULATED time: after the last input event the firmware
// gets a reaction window, then the panel must have been quiet (no SPI) for a
// while. Counting instructions doesn't work: the firmware only redraws when
// content changes (an idle screen sends no SPI at all), and a parked core
// advances emulated time without executing instructions.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { newCore } from '../engine.mjs';
import { ST7789 } from '../st7789.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
export const DEFAULT_UF2 = resolve(HERE, '..', 'icaptain-sim.uf2');
const FRAME_PX = 240 * 240;

export class IcapSimHeadless {
  // `dual`: emulate core1 too (undefined: ICAP_SIM_DUAL, else the default;
  // engine.mjs).
  constructor(uf2Path = DEFAULT_UF2, { dual } = {}) {
    this.uf2Path = uf2Path;
    this.dual = dual;
    this.boot();
  }

  // (Re)create the emulator from the uf2 currently on disk and run to first frame.
  boot() {
    this.lcd = new ST7789(240, 240);
    this.core = newCore({ uf2: readFileSync(this.uf2Path), lcd: this.lcd, dual: this.dual });
    this.sim = this.core.sim;
    this.bootedAt = Date.now();
    // Pump PAST the initial black clear (240x240 fill = one frame) into the first
    // real UI paint, then let it settle so the screenshot is the home screen.
    const base = this.lcd.pixelsWritten;
    this.core.runFor({ maxWallMs: 20_000, stop: () => this.lcd.pixelsWritten - base >= FRAME_PX * 1.5 });
    this.settle({ maxWallMs: 4_000 });
    return this.stats();
  }

  reload() { return this.boot(); } // after ./build_pico.sh rewrites the uf2

  get instrs() { return this.core.instrs; }
  get faulted() { return this.core.faulted; }

  // Run until settled: nothing scheduled, >= reactMs emulated since the last
  // input event, the panel quiet for >= quietMs, and the firmware back to idle
  // passes (no CPU-bound stretch — a screen build, a redraw — for >= quietMs;
  // a build can run well past quietMs before its first pixel goes out).
  // Bounded by maxWallMs.
  settle({ maxWallMs = 15_000, reactMs = 60, quietMs = 40 } = {}) {
    const c = this.core, clock = c.clock;
    const startNs = clock.nanos;
    c.runFor({
      maxWallMs,
      stop: () => !c.busy &&
        clock.nanos - Math.max(startNs, c.lastInputNs) >= reactMs * 1e6 &&
        clock.nanos - c.lastSpiNs >= quietMs * 1e6 &&
        (!c.everParked || (!c.working && clock.nanos - c.lastBusyNs >= quietMs * 1e6)),
    });
  }
  // Run a fixed span of emulated time (e.g. to watch an animation or a timeout).
  // MIDI in, as raw bytes (it's read on the firmware's next pass); false for
  // an image that can't hear MIDI.
  sendMidi(bytes) { const ok = this.core.sendMidi(bytes); this.settle(); return ok; }
  takeMidi() { return this.core.takeMidi(); }
  idle(emuMs) { this.core.runFor({ untilNs: this.core.clock.nanos + emuMs * 1e6, maxWallMs: 60_000 }); }

  // ---- input (each settles; switchDown/Up for chords + long holds) ---------
  switchDown(i) { this.core.switchDown(i); }
  switchUp(i) { this.core.switchUp(i); }
  tapSwitch(i) { this.core.switchDown(i); this.core.switchUp(i); this.settle(); }
  tapEncoder() { this.core.encoderDown(); this.core.encoderUp(); this.settle(); }
  holdEncoder(emuMs = 1600) { this.core.holdEncoder(emuMs); this.settle({ maxWallMs: 40_000 }); }
  encoderTurn(dir = 1, steps = 1) { this.core.encoderTurn(dir, steps); this.settle({ maxWallMs: 18_000 }); }
  setExpression(j, frac) { this.core.setExpression(j, frac); this.settle(); }
  setPower(p) { this.core.setPower(p); this.settle(); }

  // ---- outputs ---------------------------------------------------------------
  screenshotPngBase64() { return this.lcd.toPNG().toString('base64'); }
  getLeds() { return this.core.getLeds(); }
  stats() {
    return {
      instrs: this.core.instrs,
      emuMs: +this.core.emuMs().toFixed(0),
      pixelsWritten: this.lcd.pixelsWritten,
      fault: this.core.faulted,
      power: { ...this.core.power },
      exp: this.core.exp.map((v) => +v.toFixed(3)),
      uptimeS: +((Date.now() - this.bootedAt) / 1000).toFixed(1),
      uf2: this.uf2Path,
      dual: !!this.core.dual,
      ...(this.core.dual ? { coreInstrs: this.core.coreInstrs() } : {}),
    };
  }
}
