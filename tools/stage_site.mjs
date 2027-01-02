// Stage the published site (.github/workflows/pages.yml): the simulator page and
// the editor, built (sim/web/build.sh, web/editor/build.sh), as static files.
//
//   node tools/stage_site.mjs [out] [--keep URL]        # out: build/site by default
//
//   out/index.html            the simulator page (sim/web/index.html)
//   out/diag.html             its diagnostics
//   out/sim.<hash>.js ...     their scripts and styles
//   out/assets/               the engines and the firmware (sim/web/assets/, named already)
//   out/editor/index.html     the editor (web/editor/app/index.html)
//   out/editor/app.<hash>.js  ...its own scripts and styles (the simulator's is out/sim.<hash>.js)
//   out/docs/                 the docs (docs/build.sh), when built: as they are
//
// Every file but a page is named by its content, and the pages are rewritten to
// match, so an update is atomic: a page fetched after it gets only new files,
// one fetched before only old ones, and what didn't change keeps its name. A
// deploy replaces the whole site, though, and a page loaded before it (an
// editor left open, or one Pages let the browser keep: it can't set cache
// headers, max-age=600 and an ETag) still fetches its firmware by the old
// names on Connect: `--keep URL` (the live site) copies the files the live
// pages load into this one too, so the deploy before stays whole. (Nothing
// there, as on the first deploy: nothing kept.) The scripts are minified
// (esbuild; top-level names kept, so the pages' globals stay as they are).
import { readFileSync, writeFileSync, mkdirSync, rmSync, readdirSync, copyFileSync, existsSync } from 'node:fs';
import { createHash } from 'node:crypto';
import { createRequire } from 'node:module';
import { join, dirname, relative, resolve, basename, extname, posix } from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const args = process.argv.slice(2);
const ki = args.indexOf('--keep');
const KEEP = ki >= 0 ? args.splice(ki, 2)[1] : null;
const OUT = resolve(args[0] ?? join(ROOT, 'build/site'));
const esbuild = createRequire(join(ROOT, 'sim/package.json'))('esbuild');

const PAGES = [   // [source, where it goes in the site]
  ['sim/web/index.html', 'index.html'],
  ['sim/web/diag.html', 'diag.html'],
  ['web/editor/app/index.html', 'editor/index.html'],
];
const ASSETS = join(ROOT, 'sim/web/assets');
for (const f of [...PAGES.map(([p]) => p), 'sim/web/sim.bundle.js', 'sim/web/sim.js', 'web/editor/app/app.js']) {
  if (!existsSync(join(ROOT, f))) throw new Error(`no ${f}: build it first (sim/web/build.sh, web/editor/build.sh)`);
}

rmSync(OUT, { recursive: true, force: true });
mkdirSync(join(OUT, 'assets'), { recursive: true });
for (const f of readdirSync(ASSETS)) copyFileSync(join(ASSETS, f), join(OUT, 'assets', f));

// A page's script or stylesheet, minified (scripts), named by its content, put
// beside the first page that loads it: its path in the site.
const placed = new Map();
function place(src, dir) {
  if (placed.has(src)) return placed.get(src);
  let bytes = readFileSync(src);
  const ext = extname(src);
  if (ext === '.js') bytes = Buffer.from(esbuild.transformSync(bytes.toString('utf8'), { minify: true, loader: 'js', legalComments: 'none' }).code);
  const name = `${basename(src, ext)}.${createHash('sha256').update(bytes).digest('hex').slice(0, 8)}${ext}`;
  mkdirSync(join(OUT, dir), { recursive: true });
  writeFileSync(join(OUT, dir, name), bytes);
  const at = posix.join(dir, name);
  placed.set(src, at);
  return at;
}

for (const [src, dest] of PAGES) {
  const from = dirname(join(ROOT, src)), destDir = posix.dirname(dest);
  const html = readFileSync(join(ROOT, src), 'utf8').replace(/(<(?:script|link)\b[^>]*?\b(?:src|href)=")([^"]+)(")/g, (m, a, url, b) => {
    if (/^([a-z]+:|\/\/|#)/i.test(url)) return m;                  // another site's (fonts), or none
    const file = resolve(from, url);
    if (!file.startsWith(ROOT + '/') || !existsSync(file)) throw new Error(`${src}: ${url} isn't a file here`);
    return a + posix.relative(destDir, place(file, destDir)) + b;
  });
  mkdirSync(join(OUT, destDir), { recursive: true });
  writeFileSync(join(OUT, dest), html);
}
writeFileSync(join(OUT, '.nojekyll'), '');
if (KEEP) await keep(KEEP.endsWith('/') ? KEEP : KEEP + '/');

// The live site's files that its pages load (and theirs: the engines and the
// firmware the simulator's script names, the firmware's parts), copied in
// where this site hasn't the same.
async function keep(base) {
  const got = async (path) => {
    try {
      const r = await fetch(new URL(path, base));
      return r.ok ? Buffer.from(await r.arrayBuffer()) : null;
    } catch { return null; }
  };
  const named = /^[\w.-]+\.[0-9a-f]{8}\.\w+$/;
  const kept = [];
  const add = async (path) => {
    if (!named.test(posix.basename(path)) || existsSync(join(OUT, path))) return null;
    const b = await got(path);
    if (!b) return null;
    mkdirSync(dirname(join(OUT, path)), { recursive: true });
    writeFileSync(join(OUT, path), b);
    kept.push(path);
    return b;
  };
  for (const [, dest] of PAGES) {
    const html = await got(dest);
    if (!html) continue;
    for (const [, url] of html.toString('utf8').matchAll(/<(?:script|link)\b[^>]*?\b(?:src|href)="([^"]+)"/g)) {
      if (/^([a-z]+:|\/\/|#|\/)/i.test(url)) continue;
      const path = posix.normalize(posix.join(posix.dirname(dest), url));
      if (path.startsWith('..')) continue;
      const b = await add(path);
      if (!b || !path.endsWith('.js')) continue;
      // The simulator's script: what it fetches, in assets/ beside it.
      const dir = posix.join(posix.dirname(path), 'assets');
      for (const [name] of b.toString('utf8').matchAll(/\b(?:host|nemu|firmware)\.[0-9a-f]{8}\.(?:wasm|json)\b/g)) {
        const f = await add(posix.join(dir, name));
        if (f && name.endsWith('.json')) {
          const fw = JSON.parse(f.toString('utf8'));
          for (const p of [...(fw.parts ?? []), ...Object.values(fw.images ?? {})]) await add(posix.join(dir, p.file));
        }
      }
    }
  }
  console.log(`>> kept from ${base}: ${kept.length ? kept.join(', ') : 'nothing'}`);
}

// The docs (docs/build.sh), as they're built, when they are: out/docs/.
const DOCS = join(ROOT, 'build/docs');
if (existsSync(join(DOCS, 'index.html'))) {
  const copy = (from, to) => {
    mkdirSync(to, { recursive: true });
    for (const e of readdirSync(from, { withFileTypes: true })) {
      if (e.isDirectory()) copy(join(from, e.name), join(to, e.name));
      else if (e.name !== 'book.json') copyFileSync(join(from, e.name), join(to, e.name));
    }
  };
  copy(DOCS, join(OUT, 'docs'));
}

let total = 0;
const list = (dir) => readdirSync(dir, { withFileTypes: true }).flatMap((e) =>
  e.isDirectory() ? list(join(dir, e.name)) : [join(dir, e.name)]);
for (const f of list(OUT).sort()) {
  const n = readFileSync(f).length;
  total += n;
  console.log(`   ${relative(OUT, f).padEnd(36)} ${String(n).padStart(9)}`);
}
console.log(`>> staged ${relative(process.cwd(), OUT) || '.'}: ${(total / 1048576).toFixed(1)} MB`);
