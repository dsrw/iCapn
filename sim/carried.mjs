// The firmware build_pico.sh made, as node tools carry it (the editor's comes
// packed: sim/web/pack.mjs): the uf2 (the bootloader, slot A, the slot record)
// and the images besides it, slot B's and the updater's (sim/firmware.mjs).
//   const { uf2, extra, firmware } = carriedFirmware();     // firmware: readFirmware's
import { readFileSync, existsSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { readFirmware } from './firmware.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));

export function carriedFirmware(dir = HERE) {
  const uf2 = readFileSync(join(dir, 'icaptain-sim.uf2'));
  const file = (f) => (existsSync(join(dir, f)) ? readFileSync(join(dir, f)) : null);
  const extra = { b: file('icaptain-sim-b.bin'), updater: file('icap-updater.bin') };
  return { uf2, extra, firmware: readFirmware(uf2, extra) };
}
