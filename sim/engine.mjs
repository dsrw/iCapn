// Which emulator the node tools run the firmware on: the Nim emulator
// (nemu/nemu-core.mjs's NemuCore, from ../build/nemu.wasm, which nemu/build.sh
// makes: the default) or stock rp2040js (core.mjs's IcapCore, the reference it's
// checked against). ICAP_SIM_ENGINE=js picks rp2040js; both take the same
// options and behave the same.
//
// ICAP_SIM_ENGINE=host runs no emulator at all: the firmware's own code built
// to wasm over a host HAL (host/host-core.mjs's HostCore, from ../build/host.wasm,
// which host/build.sh makes). The uf2 and `dual` don't apply to it.
//
// ICAP_SIM_DUAL=1 emulates the second core too (the Nim emulator only), =0 one
// core; an explicit `dual` option wins. Default: DUAL_DEFAULT.

import { readFileSync, existsSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { IcapCore } from './core.mjs';
import { NemuCore } from './nemu/nemu-core.mjs';
import { HostCore } from './host/host-core.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
export const NEMU_WASM = resolve(HERE, '..', 'build', 'nemu.wasm');

let module = null;
export function nemuModule(path = NEMU_WASM) {
  if (!module && !existsSync(path)) throw new Error(`no ${path}: build it with sim/nemu/build.sh (or ICAP_SIM_ENGINE=js)`);
  return module ??= new WebAssembly.Module(readFileSync(path));
}

export const HOST_WASM = resolve(HERE, '..', 'build', 'host.wasm');
let hostMod = null;
export function hostModule(path = HOST_WASM) {
  if (!hostMod && !existsSync(path)) throw new Error(`no ${path}: build it with sim/host/build.sh`);
  return hostMod ??= new WebAssembly.Module(readFileSync(path));
}

export const DUAL_DEFAULT = true;    // not slower than one core (bench_dual.sh), and as on silicon
export const dualFromEnv = (env = process.env.ICAP_SIM_DUAL) =>
  env === undefined || env === '' ? DUAL_DEFAULT : env !== '0';

export function newCore(opts, engine = process.env.ICAP_SIM_ENGINE || 'nemu') {
  const dual = opts.dual ?? (engine === 'js' && !process.env.ICAP_SIM_DUAL ? false : dualFromEnv());
  if (engine === 'nemu') return new NemuCore({ ...opts, dual, nemu: nemuModule() });
  if (engine === 'js') return new IcapCore({ ...opts, dual });
  if (engine === 'host') return new HostCore({ ...opts, host: hostModule() });
  throw new Error(`unknown ICAP_SIM_ENGINE '${engine}' (js, nemu or host)`);
}
