// Which emulator the node tools run the firmware on: rp2040js (core.mjs's
// IcapCore, the default) or the Nim port (nemu/nemu-core.mjs's NemuCore, from
// ../build/nemu.wasm, which nemu/build.sh makes). Pick with ICAP_SIM_ENGINE=nemu
// (or js); both take the same options and behave the same.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { IcapCore } from './core.mjs';
import { NemuCore } from './nemu/nemu-core.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
export const NEMU_WASM = resolve(HERE, '..', 'build', 'nemu.wasm');

let module = null;
export function nemuModule(path = NEMU_WASM) {
  return module ??= new WebAssembly.Module(readFileSync(path));
}

export function newCore(opts, engine = process.env.ICAP_SIM_ENGINE || 'js') {
  if (engine === 'nemu') return new NemuCore({ ...opts, nemu: nemuModule() });
  if (engine === 'js') return new IcapCore(opts);
  throw new Error(`unknown ICAP_SIM_ENGINE '${engine}' (js or nemu)`);
}
