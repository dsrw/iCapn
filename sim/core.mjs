// PedalCore (pedal-core.mjs) on stock rp2040js: the reference engine the Nim
// emulator (nemu/) is checked against (emu_bench.mjs, nemu/fuzz.mjs), and
// ICAP_SIM_ENGINE=js (engine.mjs). Node only in practice; the page bundles the
// Nim emulator.

import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { bootromB1 } from './vendor/bootrom.mjs';
import { executeBatch } from './rp2040js-batch.mjs';
import {
  PedalCore, uf2ToFlash, storeToFlash, RULES_OFFSET, CONFIG_OFFSET, DC, CYC_NS, FLASH_START, LONG_RUN_NS,
} from './pedal-core.mjs';

export * from './pedal-core.mjs';

export class IcapCore extends PedalCore {
  _init({ uf2, store, dual }) {
    if (dual) throw new Error('rp2040js is single-core: dual-core needs the Nim emulator (ICAP_SIM_ENGINE=nemu)');
    this.dual = false;
    this.sim = new Simulator();
    this.clock = this.sim.clock;
    this.mcu = this.sim.rp2040;
    this.mcu.logger = new ConsoleLogger(LogLevel.Error);
    this.mcu.loadBootrom(bootromB1);
    uf2ToFlash(uf2, this.mcu.flash);
    if (store?.program?.length) storeToFlash(this.mcu.flash, RULES_OFFSET, 'IRP1', store.program);
    if (store?.config?.length) storeToFlash(this.mcu.flash, CONFIG_OFFSET, 'ICF1', store.config);
    this.mcu.spi[1].onTransmit = (v) => {
      this.lcd.push(this.mcu.gpio[DC].outputValue, v);
      this.lastSpiNs = this.clock.nanos;
      this.mcu.spi[1].completeTransmit(0);
    };
    // The PIO TX FIFO MUST be drained or pio_sm_put_blocking spins forever and
    // the firmware never draws.
    this.mcu.pio[0].machines[0].writeFIFO = (w) => this._pioWord(w);
    // rp2040js steps an enabled PIO on its own, in wall-clock setTimeouts, which
    // would keep node running after the tool is done: unref them.
    for (const pio of this.mcu.pio) {
      const run = pio.run.bind(pio);
      pio.run = () => { run(); pio.runTimer?.unref?.(); };
    }
    this.mcu.core.PC = FLASH_START; // boot2; bootrom resident for ROM lookups
  }
  _setPin(pin, value) { this.mcu.gpio[pin].setInputValue(value); }
  _adcValues() { return this.mcu.adc.channelValues; }
  _sram() { return this.mcu.sram; }
  // The core's registers r0..r15.
  registers() { return this.mcu.core.registers; }

  // `left` steps of runFor (an instruction, or one fast-forward of a parked
  // core), until `untilNs`.
  _runSteps(left, untilNs) {
    const { clock, mcu } = this, core = mcu.core;
    while (left > 0 && clock.nanos < untilNs) {
      if (this._encQueue.length && clock.nanos >= this._encNextNs) this._encEdge();
      if (core.waiting) {
        if (this._running) {
          this._running = false; this.everParked = true;
          if (clock.nanos - this._runStartNs > LONG_RUN_NS) this.lastBusyNs = clock.nanos;
        }
        const na = clock.nanosToNextAlarm;
        let dt = Number.isFinite(na) && na > 0 ? na : 1000;
        if (clock.nanos + dt > untilNs) dt = Math.max(1, untilNs - clock.nanos);
        clock.tick(dt);
        left--; this.instrs++;
      } else {
        if (!this._running) { this._running = true; this._runStartNs = clock.nanos; }
        // Run instructions until the core parks, `untilNs`, or the next encoder edge
        // is due (it is applied between instructions, above).
        const stopNs = this._encQueue.length ? Math.min(untilNs, this._encNextNs) : untilNs;
        const n = executeBatch(core, left, clock, CYC_NS, stopNs);
        left -= n; this.instrs += n;
      }
    }
  }

}
