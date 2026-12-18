// The browser simulator's files (sim/web/build.sh runs this): the engines and the
// firmware as binary files named by their content (web/assets/), and the code
// that fetches them as one script (web/sim.bundle.js), told their names.
//
//   web/assets/host.<hash>.wasm        the host engine (../build/host.wasm)
//   web/assets/nemu.<hash>.wasm        the Nim emulator (../build/nemu.wasm)
//   web/assets/firmware.<hash>.json    the firmware carried (icaptain-sim.uf2): version,
//                                      build, slots, and its parts' files (firmware.mjs)
//   web/assets/fw-<offset>.<hash>.gz   each run of its flash, gzipped (the bootloader,
//                                      slot A, the slot record)
//   web/assets/fw-b.<hash>.gz          slot B's image (icaptain-sim-b.bin), and the
//   web/assets/fw-updater.<hash>.gz    updater's (icap-updater.bin), gzipped: sent, never booted
//
// A file's name changes when its bytes do, so a page never mixes two builds' and
// a server can let the rest be revalidated (or kept) cheaply. The old files go.
import { readFileSync, writeFileSync, mkdirSync, readdirSync, unlinkSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { gzipSync } from 'node:zlib';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from 'esbuild';
import { packFirmware, toUf2 } from '../firmware.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const SIM = join(HERE, '..'), ROOT = join(SIM, '..');
const DIR = 'assets/', OUT = join(HERE, DIR);
mkdirSync(OUT, { recursive: true });
for (const f of readdirSync(OUT)) if (/\.[0-9a-f]{8}\.(wasm|json|gz)$/.test(f)) unlinkSync(join(OUT, f));

const hash = (b) => createHash('sha256').update(b).digest('hex').slice(0, 8);
const put = (stem, ext, bytes) => {
  const name = `${stem}.${hash(bytes)}.${ext}`;
  writeFileSync(join(OUT, name), bytes);
  return name;
};

const uf2 = new Uint8Array(readFileSync(join(SIM, 'icaptain-sim.uf2')));
const besides = (f) => (existsSync(join(SIM, f)) ? readFileSync(join(SIM, f)) : null);
const { meta, parts, images } = packFirmware(uf2, { b: besides('icaptain-sim-b.bin'), updater: besides('icap-updater.bin') });
if (!images.b || !images.updater) throw new Error('no sim/icaptain-sim-b.bin or sim/icap-updater.bin: run ./build_pico.sh');
const again = toUf2(meta.parts.map((p, k) => ({ offset: p.offset, bytes: parts[k] })), meta.uf2);
if (again.length !== uf2.length || again.some((b, i) => b !== uf2[i])) throw new Error('the firmware\'s parts don\'t make its uf2 again');
meta.parts.forEach((p, k) => { p.file = put(`fw-${p.offset.toString(16).padStart(6, '0')}`, 'gz', gzipSync(parts[k], { level: 9 })); });
for (const [name, d] of Object.entries(meta.images)) d.file = put(`fw-${name}`, 'gz', gzipSync(images[name], { level: 9 }));

const assets = {
  dir: DIR,
  host: put('host', 'wasm', readFileSync(join(ROOT, 'build/host.wasm'))),
  nemu: put('nemu', 'wasm', readFileSync(join(ROOT, 'build/nemu.wasm'))),
  firmware: put('firmware', 'json', Buffer.from(JSON.stringify(meta))),
};
await build({
  entryPoints: [join(HERE, 'sim-entry.mjs')], bundle: true, format: 'iife', platform: 'browser',
  outfile: join(HERE, 'sim.bundle.js'), define: { __ICAP_ASSETS__: JSON.stringify(assets) }, logLevel: 'warning',
});
for (const f of readdirSync(OUT).sort()) console.log(`   ${DIR}${f}  ${readFileSync(join(OUT, f)).length} bytes`);
console.log(`   sim.bundle.js  ${readFileSync(join(HERE, 'sim.bundle.js')).length} bytes`);
