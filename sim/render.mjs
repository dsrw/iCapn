// Headless render: boot the sim uf2, run until the home screen settles, write a
// PNG and report the WS2812 LED colors. The quick "see the screen" tool.
//
//   node render.mjs [uf2] [outPng] [--swap]

import { writeFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { IcapSimHeadless, DEFAULT_UF2 } from './mcp/driver.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const args = process.argv.slice(2);
const pos = args.filter((a) => !a.startsWith('--'));
const UF2 = pos[0] ? resolve(pos[0]) : DEFAULT_UF2;
const OUT = pos[1] ?? 'screen.png';

const t0 = Date.now();
const d = new IcapSimHeadless(UF2);
if (args.includes('--swap')) { d.lcd.swap = true; d.reload(); }
if (d.lcd.pixelsWritten > 0) writeFileSync(OUT, d.lcd.toPNG());
console.log(JSON.stringify({
  ok: !d.faulted, ...d.stats(), wallMs: Date.now() - t0,
  madctl: '0x' + d.lcd.madctl.toString(16), colmod: '0x' + d.lcd.colmod.toString(16),
  leds: d.getLeds(), wrotePng: d.lcd.pixelsWritten > 0 ? OUT : null,
}, null, 2));
exitWhenIdle(0);
