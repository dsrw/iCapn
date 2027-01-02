// Every screenshot of the docs: each shots file in turn (pedal.mjs, start.mjs, editor-*.mjs, apps.mjs).
// `ONLY=<regex> node docs/shots/all.mjs` remakes just the shots whose names match.
// Needs the built firmware, simulator and editor (CLAUDE.md, "Build / flash / test") and build/rulesc.
import { readdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
const HERE = dirname(fileURLToPath(import.meta.url));
for (const f of readdirSync(HERE).filter((f) => f.endsWith('.mjs') && !['lib.mjs', 'all.mjs'].includes(f)).sort()) {
  console.log(`-- ${f}`);
  execFileSync(process.execPath, [join(HERE, f)], { stdio: 'inherit' });
}
