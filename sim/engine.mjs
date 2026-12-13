// Which emulator the node tools run the firmware on: the Nim emulator
// (nemu/nemu-core.mjs's NemuCore, from ../build/nemu.wasm, which nemu/build.sh
// makes: the default) or stock rp2040js (core.mjs's IcapCore, the reference it's
// checked against). ICAP_SIM_ENGINE=js picks rp2040js; both take the same
// options and behave the same.
//
// ICAP_SIM_DUAL=1 emulates the second core too (the Nim emulator only), =0 one
// core; an explicit `dual` option wins. Default: DUAL_DEFAULT.

import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { IcapCore } from './core.mjs';
import { NemuCore } from './nemu/nemu-core.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
export const NEMU_WASM = resolve(HERE, '..', 'build', 'nemu.wasm');

let module = null;
export function nemuModule(path = NEMU_WASM) {
  if (!module && !existsSync(path)) throw new Error(`no ${path}: build it with sim/nemu/build.sh (or ICAP_SIM_ENGINE=js)`);
  return module ??= new WebAssembly.Module(readFileSync(path));
}

export const DUAL_DEFAULT = true;    // not slower than one core (bench_dual.sh), and as on silicon
export const dualFromEnv = (env = process.env.ICAP_SIM_DUAL) =>
  env === undefined || env === '' ? DUAL_DEFAULT : env !== '0';

export function newCore(opts, engine = process.env.ICAP_SIM_ENGINE || 'nemu') {
  const dual = opts.dual ?? (engine === 'js' && !process.env.ICAP_SIM_DUAL ? false : dualFromEnv());
  if (engine === 'nemu') return new NemuCore({ ...opts, dual, nemu: nemuModule() });
  if (engine === 'js') return new IcapCore({ ...opts, dual });
  throw new Error(`unknown ICAP_SIM_ENGINE '${engine}' (js or nemu)`);
}
