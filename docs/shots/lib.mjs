// The docs' screenshots (node docs/shots/all.mjs makes them all): the pedal's screen from the emulator running the
// real firmware, and the editor in headless Chrome. Each shots file (pedal.mjs, editor.mjs, …)
// imports these and writes PNGs into docs/book/images/<section>/.
import { readFileSync, writeFileSync, mkdirSync, mkdtempSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';

export const ROOT = join(dirname(fileURLToPath(import.meta.url)), '../..');
export const IMAGES = join(ROOT, 'docs/book/images');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
export const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

// Only the shots whose names match ONLY (a regular expression), if it's set.
const ONLY = process.env.ONLY ? new RegExp(process.env.ONLY) : null;
export const wanted = (name) => !ONLY || ONLY.test(name);

export function out(section, name) {
  mkdirSync(join(IMAGES, section), { recursive: true });
  return join(IMAGES, section, `${name}.png`);
}

export function example(name) {
  return JSON.parse(readFileSync(join(ROOT, 'dsl/examples', `${name}.json`), 'utf8'));
}

// ---- The pedal's screen ------------------------------------------------------------------------
// A pedal booted with `doc` (a rig document, or none: the firmware's own), on the emulator.
// `shot(section, name)` writes the screen as a 240 x 240 PNG (the docs' CSS draws it larger, pixelated).
export async function pedal(doc = null, { engine = 'nemu' } = {}) {
  const { newCore } = await import(join(ROOT, 'sim/engine.mjs'));
  const { ST7789 } = await import(join(ROOT, 'sim/st7789.mjs'));
  let store;
  if (doc) {
    const dir = mkdtempSync(join(tmpdir(), 'icapn-shots-'));
    writeFileSync(join(dir, 'rig.json'), JSON.stringify(doc));
    execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'rig.json'), join(dir, 'out')]);
    store = { program: readFileSync(join(dir, 'out.rules')), config: readFileSync(join(dir, 'out.cfg')) };
    rmSync(dir, { recursive: true, force: true });
  }
  const lcd = new ST7789(240, 240);
  const core = newCore({ uf2: readFileSync(join(ROOT, 'sim/icaptain-sim.uf2')), lcd, store }, engine);
  const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 120_000 });
  run(2500);
  const p = {
    core, lcd, run,
    tap(i, ms = 120) { core.switchDown(i); run(ms); core.switchUp(i); run(400); },
    down(i) { core.switchDown(i); run(80); },
    up(i) { core.switchUp(i); run(400); },
    hold(i, ms = 1200) { core.switchDown(i); run(ms); },
    turn(dir = 1, steps = 1) { core.encoderTurn(dir, steps); run(500); },
    press() { core.encoderDown(); run(100); core.encoderUp(); run(500); },
    holdEncoder(ms = 1600) { core.encoderDown(); run(ms); core.encoderUp(); run(600); },
    expression(j, frac) { core.setExpression(j, frac); run(400); },
    midi(bytes) { core.sendMidi(bytes); run(300); },
    shot(section, name) {
      if (!wanted(name)) return;
      writeFileSync(out(section, name), lcd.toPNG());
      console.log('pedal', section + '/' + name);
    },
  };
  return p;
}

// ---- The editor --------------------------------------------------------------------------------
// The editor in headless Chrome, served from the repo. `open(query)` loads the editor
// (`?example=clovis-comet`, …); `shot(section, name, selector?, pad?)` writes the page, or just the
// element `selector` with `pad` pixels around it. `ev(js)` runs `js` in the page. The helpers
// `__t` (below) are in the page after `open`.
export async function editor({ width = 1400, height = 900, theme = 'dark', scale = 2 } = {}) {
  const { server, chrome } = await import(join(ROOT, 'sim/editor-harness.mjs'));
  const srv = await server(ROOT);
  const { proc, ws } = await chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-shots-ed-')));
  let id = 0;
  const pending = new Map();
  const errors = [];
  ws.addEventListener('message', (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description);
  });
  const send = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  await send('Runtime.enable');
  await send('Page.enable');
  const size = async (w, h) => send('Emulation.setDeviceMetricsOverride', { width: w, height: h, deviceScaleFactor: scale, mobile: false });
  await size(width, height);
  await send('Emulation.setEmulatedMedia', { features: [{ name: 'prefers-color-scheme', value: theme }] });
  const ev = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error in the page');
    return r.result?.result?.value;
  };
  const until = async (js, ms = 10_000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(60); }
  };
  const frame = () => ev(`new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() => r(1))))`);
  const e = {
    send, ev, until, frame, errors, size,
    async open(query = '?example=clovis-comet', { fresh = true } = {}) {
      if (fresh) await send('Storage.clearDataForOrigin', { origin: `http://127.0.0.1:${srv.port}`, storageTypes: 'local_storage' });
      await send('Page.navigate', { url: `http://127.0.0.1:${srv.port}/web/editor/app/${query}` });
      await until(`!!document.querySelector('#left') && typeof IcapSim !== 'undefined'`, 20_000);
      await sleep(1500);
      await ev(HELPERS);
      await frame();
    },
    async shot(section, name, selector = null, pad = 8) {
      if (!wanted(name)) return;
      await frame();
      let clip;
      if (selector) {
        const r = await ev(`(() => { const els = [...document.querySelectorAll(${JSON.stringify(selector)})].filter((e) => e.getClientRects().length);
          if (!els.length) return null;
          const rs = els.map((e) => e.getBoundingClientRect());
          const x = Math.min(...rs.map((r) => r.left)), y = Math.min(...rs.map((r) => r.top));
          return { x, y, w: Math.max(...rs.map((r) => r.right)) - x, h: Math.max(...rs.map((r) => r.bottom)) - y }; })()`);
        if (!r) { console.log('MISSING', section + '/' + name, selector); return; }
        clip = { x: Math.max(0, r.x - pad), y: Math.max(0, r.y - pad), width: r.w + 2 * pad, height: r.h + 2 * pad, scale: 1 };
      }
      const s = await send('Page.captureScreenshot', { format: 'png', ...(clip ? { clip } : {}) });
      writeFileSync(out(section, name), Buffer.from(s.result.data, 'base64'));
      console.log('editor', section + '/' + name);
    },
    close() { try { ws.close(); } catch {} proc.kill(); (srv.stop ?? srv.close)?.call(srv); },
  };
  return e;
}

// In the page: text of some elements; a click on an element (with ⌘/Ctrl for selecting in Play);
// a footswitch of the drawing, a tab, gear on the left; Select / Play.
const HELPERS = `
  window.__t = {
    mac: /mac|iphone|ipad/i.test((navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform),
    text: (s) => [...document.querySelectorAll(s)].map((e) => e.textContent.trim()).join(' | '),
    click(sel, words) {
      const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words));
      if (!b) return 'no ' + sel + ' ' + (words || '');
      b.click(); return 'ok';
    },
    hit(el, m = '') {
      if (!el) return 'missing';
      const o = { bubbles: true, cancelable: true, button: 0 };
      if (m.includes('sel')) o[__t.mac ? 'metaKey' : 'ctrlKey'] = true;
      if (m.includes('alt')) o.altKey = true;
      el.dispatchEvent(new PointerEvent('pointerdown', o));
      window.dispatchEvent(new PointerEvent('pointerup', o));
      el.dispatchEvent(new MouseEvent('click', o));
      return 'ok';
    },
    sw(i, m = '') { return __t.hit(document.querySelector('#left .sw[data-id="' + i + '"]'), m); },
    item: (t, id) => document.querySelector('#left [data-t="' + t + '"][data-id="' + id + '"]'),
    gear(id) { return __t.hit(__t.item('gear', id)); },
    tab(words) { return __t.hit([...document.querySelectorAll('.ptab')].find((e) => e.textContent.includes(words))); },
    setting(v) { document.querySelector('.bar .seg .btn.' + (v === 'play' ? 'play' : 'pick')).click(); return 1; },
    sel: () => document.querySelector('.rbody')?.dataset.sel ?? '',
    info(words) {   // open the ⓘ beside the element whose text includes words
      const w = [...document.querySelectorAll('.withinfo, h4, .field, label')].find((e) => e.textContent.includes(words) && e.querySelector('.info'));
      if (!w) return 'no ⓘ by ' + words;
      w.querySelector('.info').click(); return 'ok';
    },
  }; 1`;
