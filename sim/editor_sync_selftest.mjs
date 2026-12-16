// The editor and a pedal both changing the rig, end to end in a real browser
// with no hardware (as sim/editor_connect_selftest.mjs: a fake Web MIDI piped
// to a second simulated pedal on the page). What the owner did: connected,
// with a rig that has advanced controls, changing settings in the pedal's own
// menus, a value turned several detents in a row, and changing the rig in the
// editor at the same time; then the same with the editor's own simulator,
// whose menus are the pedal's. Throughout, the pedal is asked (INFO, every
// ~100 ms) whether it says "connect the editor" and whether its menus are in use.
// It checks:
//   - the pedal never says "connect the editor" (its advanced controls never
//     lack their program, not even between an upload's config and program);
//   - a change made on the pedal is taken by the editor and never sent back
//     (no upload for an echo), and never undone;
//   - a value being turned on the pedal stays in its edit to the end (each
//     detent lands: the value it ends on is the one turned to);
//   - an editor change made while the pedal's menus are in use waits for
//     them, then goes, merged: both changes end up on both sides;
//   - both sides end with the same rig (the fingerprints agree).
//   node sim/editor_sync_selftest.mjs            both engines
//   ICAP_SIM_ENGINE=host node sim/editor_sync_selftest.mjs     one
// Needs Google Chrome (CHROME=path to override), python3, and the built
// editor and simulator (web/editor/build.sh, sim/web/build.sh).
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = process.env.ICAP_ROOT ?? join(HERE, '..');     // (another checkout's build: to compare)
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const SHOTS = process.env.SHOTS ?? '';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// The fake Web MIDI and the "real" pedal (as editor_connect_selftest's), and
// every simulator the page makes, in window.__sims; every upload in __uploads.
const SHIM = `(() => {
  const NAME = "iCap'n MIDI Controller";
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null };
  let sim = null, inp = null, out = null;
  window.__sims = [];
  let S = null;
  Object.defineProperty(window, 'IcapSim', { configurable: true, get: () => S, set(v) {
    S = function (o) { const s = new v(o); window.__sims.push(s); return s; };
  } });
  function make() {
    sim = new IcapSim({ imageData: new ImageData(240, 240), onLeds: () => {} });
    sim.bootFast();
    sim.start();
    inp = { type: 'input', name: NAME, id: 'in-0', state: 'connected', onmidimessage: null };
    out = { type: 'output', name: NAME, id: 'out-0', state: 'connected',
            send(b) { if (this.state === 'connected') sim.sendMidi(Array.from(b)); } };
    sim._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
    setInterval(() => sim.takeMidi(), 4);
    access.inputs.set(inp.id, inp);
    access.outputs.set(out.id, out);
  }
  Object.defineProperty(navigator, 'requestMIDIAccess',
    { configurable: true, value: async () => { if (!sim) make(); return access; } });
  window.__uploads = [];
  let P = null;
  Object.defineProperty(window, 'IcapPedal', { configurable: true, get: () => P, set(v) {
    P = v;
    const upload = v.prototype.upload;
    v.prototype.upload = async function (x) {
      const r = await upload.call(this, x);
      window.__uploads.push({ ok: r.ok, busy: !!r.busy, error: r.error, n: r.replies.length, at: performance.now() });
      return r;
    };
    const connect = v.connect;
    v.connect = async (o) => (window.__editorPedal = await connect.call(v, o));
  } });
  window.__pedal = { get sim() { if (!sim) make(); return sim; } };
})();`;

async function server() {
  const port = 8900 + Math.floor(Math.random() * 400);
  const p = spawn('python3', [join(ROOT, 'tools/serve.py'), String(port)], { cwd: ROOT, stdio: 'ignore' });
  for (let i = 0; i < 50; i++) {
    await sleep(100);
    try { await fetch(`http://127.0.0.1:${port}/web/editor/app/`); return { port, stop: () => p.kill() }; } catch {}
  }
  p.kill();
  throw new Error('the server did not start');
}

async function browser() {
  const port = 9300 + Math.floor(Math.random() * 500);
  const profile = mkdtempSync(join(tmpdir(), 'icapn-sync-'));
  const chrome = spawn(CHROME, ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', 'about:blank'], { stdio: 'ignore' });
  let ws;
  for (let i = 0; i < 50 && !ws; i++) {
    await sleep(200);
    try {
      const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
      if (page) ws = new WebSocket(page.webSocketDebuggerUrl);
    } catch {}
  }
  if (!ws) throw new Error('Chrome did not start');
  await new Promise((r) => ws.addEventListener('open', r));
  let id = 0;
  const pending = new Map();
  const errors = [];
  ws.addEventListener('message', (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text);
  });
  const send = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1400, height: 900, deviceScaleFactor: 1, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: SHIM });
  const evaluate = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error');
    return r.result?.result?.value;
  };
  return { send, evaluate, errors, close: () => { ws.close(); chrome.kill(); } };
}

// In the page: clicking by text, the open rig, the pedal's screen, and
// watching a pedal (`link`) by INFO till told to stop.
const H = `
  window.__t = {
    text: (s) => [...document.querySelectorAll(s)].map((e) => e.textContent.trim()).join(' | '),
    click(sel, words) {
      const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words));
      if (!b) return 'no ' + sel + ' ' + (words || '');
      b.click(); return 'ok';
    },
    doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
    watch(link) {
      const w = { infos: [], on: true };
      (async () => {
        while (w.on) {
          try { const i = await link.readInfo(); w.infos.push({ busy: i.busy, broken: i.rulesBroken, fp: i.rig.fingerprint, t: performance.now() }); } catch {}
          await new Promise((r) => setTimeout(r, 100));
        }
      })();
      return w;
    },
  }; 1`;

// The pedal's menus, from home: hold for Setup, then Display (Setup's third),
// then "Unlit switches" (Display's sixth): turned into, a value being changed.
async function toUnlit(ev, P) {
  const run = async (js, ms) => { await ev(`${js}; 1`); await sleep(ms); };
  const push = async () => { await run(`${P}.encoderDown()`, 120); await run(`${P}.encoderUp()`, 350); };
  await run(`${P}.encoderDown()`, 1800); await run(`${P}.encoderUp()`, 500);    // Setup
  await run(`${P}.encoderTurn(1, 2)`, 350); await push();                      // Display
  await run(`${P}.encoderTurn(1, 5)`, 350);                                    // Unlit switches
  return { push, run };
}

const STEPS = [1, 2, 3, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100];
const up = (v, n) => { for (let k = 0; k < n; k++) v = STEPS.find((s) => s > v) ?? 100; return v; };

// Both sides hold the same rig: what the pedal says it holds is what the
// editor knows it holds, and the document as it would send it.
async function agree(ev, link, which) {
  for (let k = 0; k < 80; k++) {
    const r = await ev(`(async () => { const i = await ${link}.readInfo(); const p = JSON.parse(icapLiveProbe()).${which};
      return { fp: i.rig.fingerprint, ...p }; })()`).catch((e) => ({ e: String(e) }));
    if (r && r.fp === r.sent && r.sent === r.doc) return true;
    if (k === 79) console.log('  disagree:', JSON.stringify(r));
    await sleep(100);
  }
  return false;
}

// The pedal's menus and the editor at once: `who` names the pedal ("the
// pedal", "the simulator"), `P` drives it, `link` asks it, `which` is its
// part of the editor's probe ("pedal", "sim").
async function bothAtOnce(b, { who, P, link, which }) {
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(100); }
  };
  const unlit0 = await ev(`__t.doc().display?.unlit ?? 10`);
  const nUp = await ev(`__uploads.length`);
  await ev(`window.__w = __t.watch(${link}); 1`);

  // 1. A value turned on it, detent by detent; the editor takes each.
  const { push, run } = await toUnlit(ev, P);
  await push();                                                     // into the value
  for (let k = 0; k < 5; k++) await run(`${P}.encoderTurn(1, 1)`, 450);
  await sleep(1200);
  const mid = await ev(`__t.doc().display?.unlit ?? 10`);
  await push();                                                     // done with it
  await sleep(3500);
  const want1 = up(unlit0, 5);
  const unlit1 = await ev(`__t.doc().display?.unlit ?? 10`);
  check(`${who}: a value turned five detents lands, every detent (still in its edit)`, unlit1 === want1,
        JSON.stringify({ unlit0, mid, unlit1, want1 }));
  check(`${who}: ...taken here as it went`, mid === want1, `mid ${mid}`);
  check(`${who}: says "Changed on"`, /Changed (on|in)/.test(await ev(`__t.text('.notice')`)), await ev(`__t.text('.notice')`));
  const echoes = (await ev(`__uploads.slice(${nUp})`)) ?? [];
  // (A pedal's told they're in step once its menus are free: the same rig's
  // config, no program, which changes nothing there but its synced version.)
  if (link.includes('__editorPedal')) {
    check(`${who}: nothing sent back to it (no echo)`, echoes.filter((u) => u.ok).length <= 1 &&
          echoes.every((u) => u.ok || u.busy) && echoes.every((u) => u.n < 40), JSON.stringify(echoes));
    check(`${who}: ...it's told they're in step (not "edited" now)`,
          await until(`${link}.readInfo().then((i) => !i.rig.edited)`, 8000));
  }
  else check(`${who}: nothing sent back to it (no echo)`, await ev(`(window.__simUploads || 0) === 0`), String(await ev(`window.__simUploads`)));
  check(`${who}: both sides the same rig`, await agree(ev, link, which));

  // 2. (The simulator: Edit here, and its menus carry on once it's let go.)
  // Into the value again, from home; meanwhile the editor changes another
  // setting (the home screen's switches): it waits for the menus, then both.
  if (which === 'sim') {
    for (let k = 0; k < 3; k++) { await ev(`${P}.encoderDown(); setTimeout(() => ${P}.encoderUp(), 1800); 1`); await sleep(2300); }
    await ev(`__t.click('.seg button', 'Edit')`);
    await sleep(800);
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await sleep(800);
    await ev(`document.querySelector('[data-home]').dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })); 1`);
    await ev(`window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })); 1`);
    await sleep(800);
    const sw0 = await ev(`__t.doc().display?.switches ?? true`);
    const nUp2 = await ev(`(window.__simUploads || 0)`);
    await toUnlit(ev, P);
    await push();                                                   // into the value
    await run(`${P}.encoderTurn(1, 1)`, 500);
    const flipped = await ev(`__editorFlip()`);
    await sleep(800);
    await run(`${P}.encoderTurn(1, 1)`, 600);
    const midBusy = await ev(`__w.infos.slice(-4).some((i) => i.busy)`);
    const heldOff = await ev(`(window.__simUploads || 0) > ${nUp2}`);
    await push();                                                   // done with it
    // Its menus left alone: its change and the editor's, on both sides.
    const want2 = up(want1, 2);
    const settled = await until(`(async () => { const d = __t.doc(); const i = await ${link}.readInfo();
        return (d.display?.unlit ?? 10) === ${want2} && (d.display?.switches ?? true) === ${!sw0} && !i.busy; })()`, 20000);
    await sleep(2500);
    const d2 = await ev(`__t.doc().display`);
    check(`${who}: an editor change while its menus are in use waits for them`, flipped === 'ok' && midBusy && heldOff,
          JSON.stringify({ flipped, midBusy, heldOff }));
    check(`${who}: ...then both changes are kept, here`, settled && (d2?.unlit ?? 10) === want2 && (d2?.switches ?? true) === !sw0,
          JSON.stringify(d2));
    check(`${who}: ...and there: it holds this rig`, await agree(ev, link, which));
    await ev(`__t.click('.seg button', 'Play')`);
    await sleep(600);
  }

  // Out of its menus, then the rest settles.
  for (let k = 0; k < 3; k++) { await ev(`${P}.encoderDown(); setTimeout(() => ${P}.encoderUp(), 1800); 1`); await sleep(2300); }
  await sleep(1500);
  await ev(`__w.on = false; 1`);
  const infos = await ev(`__w.infos`);
  const broken = infos.filter((i) => i.broken);
  check(`${who}: never "connect the editor" (${infos.length} looks)`, infos.length > 40 && broken.length === 0,
        JSON.stringify(broken.slice(0, 3)));
}

async function scenario(engine, base) {
  console.log(`-- ${engine}`);
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(100); }
  };
  try {
    // A rig with advanced controls, open in the editor.
    const rig = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/band-rig.json'), 'utf8'));
    rig.editor = { id: 'syncbandrig0001' };
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?engine=${engine}` });
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(`localStorage.setItem('icapn-rig:syncbandrig0001', ${JSON.stringify(JSON.stringify(rig))});
      localStorage.setItem('icapn-rigs', JSON.stringify({ current: 'syncbandrig0001', order: ['syncbandrig0001'] }));
      localStorage.setItem('icapn-sim-hidden', '0'); 1`);
    await b.send('Page.reload');
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect') && __sims.length > 0`, 15000);
    await ev(H);
    check('the band rig is open', (await ev(`__t.doc().name`)) === rig.name, await ev(`__t.doc().name`));
    // A change in the editor: the home screen's switches, from Pedal settings.
    await ev(`window.__editorFlip = () => {
      const l = [...document.querySelectorAll('.rbody label.field')].find((l) => l.textContent.trim() === 'Switches');
      if (!l) return 'no Switches field: ' + document.querySelector('.rbody')?.textContent.slice(0, 80);
      const i = l.querySelector('input'), was = i.checked; i.click();
      return i.checked !== was && (__t.doc().display?.switches ?? true) === i.checked ? 'ok' : 'not changed: ' + was + ' ' + i.checked + ' ' + JSON.stringify(__t.doc().display); }; 1`);

    // ---- the editor's own simulator first (its menus are the pedal's) ----
    await ev(`__t.click('.seg button', 'Play')`);
    await sleep(600);
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await sleep(400);
    const simAt = await ev(`__sims.length - 1`);
    await ev(`window.__esim = __sims[${simAt}]; window.__simUploads = 0;
      const u = __esim.upload.bind(__esim); __esim.upload = (x) => { window.__simUploads++; return u(x); }; 1`);
    await bothAtOnce(b, { who: 'the simulator', P: '__esim', link: '__esim.link', which: 'sim' });

    // ---- a pedal, connected ----
    await ev(`__pedal.sim; 1`);
    await sleep(500);
    await ev(`__t.click('.btn.connect')`);
    check('connected', await until(`!!document.querySelector('.pedalconn')`), await ev(`__t.text('.notice')`));
    const synced = await until(`(async () => { const i = await __editorPedal.link.readInfo(); return (__t.doc().editor.synced || []).includes(i.rig.fingerprint); })()`, 30000);
    check('the pedal has this rig', synced, await ev(`__t.text('.notice')`));
    await ev(`__t.click('.seg button', 'Play')`);
    await sleep(600);
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await sleep(400);
    await bothAtOnce(b, { who: 'the pedal', P: '__pedal.sim', link: '__editorPedal.link', which: 'pedal' });

    // Editing in the editor, the pedal's screen the editor's: changes go at
    // once, and still never "connect the editor".
    await ev(`__t.click('.seg button', 'Edit')`);
    await sleep(800);
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await sleep(400);
    await ev(`window.__w = __t.watch(__editorPedal.link); 1`);
    const n0 = await ev(`__uploads.length`);
    for (let k = 0; k < 3; k++) { await ev(`__editorFlip()`); await sleep(1500); }
    const went = await until(`(async () => { const i = await __editorPedal.link.readInfo(); return (__t.doc().editor.synced || []).at(-1) === i.rig.fingerprint; })()`, 15000);
    await ev(`__w.on = false; 1`);
    const ups = await ev(`__uploads.slice(${n0})`);
    check('editing here: each change goes to the pedal', went && ups.length >= 1 && ups.every((u) => u.ok), JSON.stringify(ups));
    check('...never "connect the editor"', (await ev(`__w.infos.filter((i) => i.broken).length`)) === 0);
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

const srv = await server();
try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e === 'js' ? 'nemu' : e, `http://127.0.0.1:${srv.port}`);
} finally {
  srv.stop();
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
