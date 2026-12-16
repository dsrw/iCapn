// Scripted demo on the headless driver: boot to home, tap SW1, then hold the
// encoder (watching the hold ring fill) into Setup, writing a PNG at each stage.
//   node drive_demo.mjs   -> d_home.png, d_sw1.png, d_hold1..4.png, d_setup.png
import { writeFileSync } from 'node:fs';
import { IcapSimHeadless } from './mcp/driver.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const d = new IcapSimHeadless();
writeFileSync('d_home.png', d.lcd.toPNG());

d.tapSwitch(0);                                   // VERB
writeFileSync('d_sw1.png', d.lcd.toPNG());

const emu0 = d.core.emuMs();
d.core.encoderDown();                             // literal hold: frames while held
for (let k = 1; k <= 4; k++) { d.idle(300); writeFileSync(`d_hold${k}.png`, d.lcd.toPNG()); }
d.core.encoderUp();
d.settle();
writeFileSync('d_setup.png', d.lcd.toPNG());

console.log(JSON.stringify({ ...d.stats(), emuMsHeld: Math.round(d.core.emuMs() - emu0) }, null, 2));
exitWhenIdle(0);
