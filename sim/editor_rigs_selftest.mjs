// Your rigs: one list, the editor's and a connected pedal's (PEDAL-CONNECT.md, "Your rigs"),
// end to end in headless Chrome with a fake Web MIDI piped to a simulated pedal on the page
// (the host engine: it keeps saved rigs in RAM). Not connected, the rigs here alone, with no
// marks; connected, the pedal's merged in by id, only those in one place marked ("Only here",
// "Only on the pedal"). Opening one while connected plays it on the pedal and keeps it there
// too: one only here, one only on the pedal, and one whose two copies differ (the sync
// dialog). A row's Delete takes it from both (Undo brings back both), Remove from pedal from
// the pedal alone; a full pedal still plays the rig opened, and the row says so. And the
// examples open under the name they're listed with.
//   node sim/editor_rigs_selftest.mjs        (SHOTS=dir for screenshots)
// Needs Google Chrome (CHROME=path to override) and the built editor and simulator
// (web/editor/build.sh, sim/web/build.sh). The firmware's side (the rig it plays saved as
// another takes its place) is sim/saved_rigs_selftest.mjs's, on both engines.
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launchChrome } from './editor-harness.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const SHOTS = process.env.SHOTS ?? '';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// The fake Web MIDI: one pedal, made when MIDI is first asked for (window.__pedal), and the
// editor's connection to it (window.__editorPedal), to ask it what it keeps.
const SHIM = `(() => {
  const NAME = "iCap'n MIDI Controller";
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null };
  let sim = null, inp = null, out = null;
  function make() {
    sim = new IcapSim({ imageData: new ImageData(240, 240), onLeds: () => {} });
    sim.bootFast();
    sim.start();
    inp = { type: 'input', name: NAME, id: 'in-0', state: 'connected', onmidimessage: null };
    out = { type: 'output', name: NAME, id: 'out-0', state: 'connected',
            send(b) { if (this.state === 'connected') sim.sendMidi(Array.from(b)); } };
    sim._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
    setInterval(() => {
      const b = sim.takeMidi();
      for (let i = 0; i < b.length;) {
        const st = b[i];
        const len = st === 0xF0 ? b.indexOf(0xF7, i) + 1 - i : st >= 0xF8 ? 1 : (st & 0xE0) === 0xC0 ? 2 : 3;
        if (len <= 0) break;
        if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(b.slice(i, i + len)) });
        i += len;
      }
    }, 4);
    access.inputs.set(inp.id, inp);
    access.outputs.set(out.id, out);
  }
  Object.defineProperty(navigator, 'requestMIDIAccess',
    { configurable: true, value: async () => { if (!sim) make(); return access; } });
  let P = null;
  Object.defineProperty(window, 'IcapPedal', { configurable: true, get: () => P, set(v) {
    P = v;
    const connect = v.connect;
    v.connect = async (o) => (window.__editorPedal = await connect.call(v, o));
  } });
  window.__pedal = { get sim() { if (!sim) make(); return sim; } };
})();`;

const H = `
  window.__t = {
    text: (s) => [...document.querySelectorAll(s)].map((e) => e.textContent.trim()).join(' | '),
    click(sel, words) {
      const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words));
      if (!b) return 'no ' + sel + ' ' + (words || '');
      b.click(); return 'ok';
    },
    // Your rigs, as the menu shows them: [{name, tag, on, remove}]
    rows: () => [...document.querySelectorAll('.menu .itemrow')].map((r) => {
      const b = r.querySelector('.item'), t = b.querySelector('.tag');
      return { name: [...b.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').replace(/^✓ /, '').trim(),
               tag: t ? t.textContent : '', on: b.classList.contains('on'), remove: !!r.querySelector('.item.off') };
    }),
    row: (name) => [...document.querySelectorAll('.menu .itemrow')].find((r) => {
      const b = r.querySelector('.item');
      return [...b.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').replace(/^✓ /, '').trim() === name;
    }),
    doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
    order() { return JSON.parse(localStorage.getItem('icapn-rigs')).order; },
  }; 1`;

async function browser() {
  const { proc, ws } = await launchChrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-rigs-')));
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
  const shot = async (name) => {
    if (!SHOTS) return;
    const r = await send('Page.captureScreenshot', { format: 'png' });
    writeFileSync(join(SHOTS, `${name}.png`), Buffer.from(r.result.data, 'base64'));
  };
  return { send, evaluate, shot, errors, close: () => { ws.close(); proc.kill(); } };
}

async function run(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 10000) => {
    const end = Date.now() + ms;
    for (;;) {
      const v = await ev(js).catch(() => false);
      if (v || Date.now() > end) return v;
      await sleep(100);
    }
  };
  const menuOpen = async () => {
    if (!(await ev(`!!document.querySelector('.menuwrap.rig .menu')`))) await ev(`__t.click('.docname')`);
    await until(`!!document.querySelector('.menuwrap.rig .menu')`, 3000);
    await sleep(400);                              // (the pedal's list, read as it opens)
  };
  const menuClose = async () => {
    if (await ev(`!!document.querySelector('.menuwrap.rig .menu')`)) await ev(`__t.click('.docname')`);
  };
  const rows = async () => { await menuOpen(); return ev(`__t.rows()`); };
  const tagOf = async (name) => (await rows()).find((r) => r.name === name)?.tag;
  const clickRow = async (name, sel = '.item') => {
    await menuOpen();
    return ev(`(() => { const r = __t.row(${JSON.stringify(name)}); if (!r) return 'no row'; r.querySelector(${JSON.stringify(sel)}).click(); return 'ok'; })()`);
  };
  const menu = async (item) => { await menuOpen(); return ev(`__t.click('.menu .item', ${JSON.stringify(item)})`); };
  const saved = () => ev(`__editorPedal.link.savedRigs().then((r) => r.rigs)`);
  const onPedal = async (id) => (await saved()).filter((r) => r.id === id);
  const playing = () => ev(`__editorPedal.link.readInfo().then((i) => ({ ...i.rig }))`);
  const open = () => ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
  const connect = async () => {
    await ev(`__pedal.sim; 1`);
    await ev(`__t.click('.btn.connect')`);
    return until(`!!document.querySelector('.pedalconn.connected')`, 15000);
  };
  const disconnect = async () => {
    await ev(`__t.click('.pedalconn button')`);
    return until(`!document.querySelector('.pedalconn') && !!document.querySelector('.btn.connect')`);
  };
  const undo = () => ev(`__t.click('.notice .btn', 'Undo')`);
  const notice = () => ev(`__t.text('.notice')`);
  const settled = async (id) => until(`(async () => { const i = await __editorPedal.link.readInfo();
    return i.rig.id === ${JSON.stringify(id)} && !document.querySelector('.dialog'); })()`, 30000);

  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=host` });
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 20000);
    await ev(H);

    // ---- the examples open as they're listed -------------------------------------------------
    await menuOpen();
    const listed = await ev(`[...document.querySelectorAll('.menu h6')].find((h) => h.textContent === 'Examples') &&
      [...document.querySelectorAll('.menu > .item')].filter((e) => !/New rig|Duplicate|Delete|Open a file|Save as/.test(e.textContent))
        .map((e) => [...e.childNodes].filter((n) => n.nodeType === 3).map((n) => n.textContent).join('').trim())`);
    check('the examples are listed', Array.isArray(listed) && listed.length === 5, JSON.stringify(listed));
    await ev(`[...document.querySelectorAll('.menu > .item')].find((e) => /Loop modes/.test(e.textContent)).click(); 1`);
    await sleep(500);
    check('an example opens under the name it\'s listed with', (await open()).name === 'Loop modes', JSON.stringify(await open()));
    await menu('New rig');
    await sleep(500);
    const mine = await open();
    check('+ New rig: "My rig"', mine.name === 'My rig', JSON.stringify(mine));
    await clickRow('Loop modes');
    await sleep(500);
    const loop = await open();

    // ---- not connected: the rigs here, no marks -------------------------------------------------
    const local = await ev(`__t.order().length`);
    let r = await rows();
    check('not connected: the rigs here alone, none marked', r.length === local && r.every((x) => x.tag === '' && !x.remove),
          JSON.stringify(r));
    await b.shot('rigs-not-connected');
    await menuClose();

    // ---- connected: merged by id; only the exceptions marked -------------------------------------
    check('connected', await connect());
    check('...the open rig goes to the pedal (a new pedal), and is kept there too',
          await settled(loop.id) && await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(loop.id)}))`, 15000),
          JSON.stringify(await saved()));
    r = await rows();
    check('the open rig: in both places, no mark', r.find((x) => x.name === 'Loop modes')?.tag === '' &&
          r.find((x) => x.name === 'Loop modes')?.remove, JSON.stringify(r));
    check('...the others here: "Only here"', r.filter((x) => x.name !== 'Loop modes').every((x) => x.tag === 'Only here') &&
          r.length === local, JSON.stringify(r));
    check('...and nothing else copied to the pedal', (await saved()).length === 1, JSON.stringify(await saved()));

    // ---- opening one only here: played, kept on the pedal --------------------------------------
    await clickRow('My rig');
    check('one only here, opened: the pedal plays it', await settled(mine.id), JSON.stringify(await playing()));
    check('...and keeps it', await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`, 15000));
    check('...no longer marked', await tagOf('My rig') === '');

    // ---- one only on the pedal --------------------------------------------------------------------
    // Band rig, kept on the pedal (opened while connected), then deleted here while disconnected.
    const band = (await rows()).find((x) => x.name !== 'Loop modes' && x.name !== 'My rig');
    await clickRow(band.name);
    const bandRig = await open();
    await settled(bandRig.id);
    await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(bandRig.id)}))`, 15000);
    await clickRow('My rig');
    await settled(mine.id);
    check('disconnected', await disconnect());
    await clickRow(bandRig.name, '.item.x');
    await sleep(400);
    check('deleted, disconnected: gone from here (only)', !(await ev(`__t.order()`)).includes(bandRig.id));
    r = await rows();
    check('...not connected: no pedal rigs listed, nothing marked', r.length === local - 1 && r.every((x) => x.tag === ''), JSON.stringify(r));
    await menuClose();
    check('connected again', await connect());
    await sleep(1500);
    check('...the same rig on both: no dialog', !(await ev(`!!document.querySelector('.dialog')`)), await ev(`__t.text('.dialog h3')`));
    r = await rows();
    check('the pedal\'s one listed: "Only on the pedal"', r.find((x) => x.name === bandRig.name)?.tag === 'Only on the pedal', JSON.stringify(r));
    check('...after the rigs here', r.findIndex((x) => x.name === bandRig.name) === r.length - 1, JSON.stringify(r));
    await b.shot('rigs-connected');
    await clickRow(bandRig.name);
    check('one only on the pedal, opened: it\'s open here, under its own id',
          await until(`__t.doc().editor.id === ${JSON.stringify(bandRig.id)} && __t.doc().name === ${JSON.stringify(bandRig.name)}`, 15000),
          JSON.stringify(await open()));
    check('...the pedal plays it', await settled(bandRig.id), JSON.stringify(await playing()));
    check('...it\'s here too now (no mark), and the pedal has one copy',
          (await ev(`__t.order()`)).includes(bandRig.id) && await tagOf(bandRig.name) === '' && (await onPedal(bandRig.id)).length === 1);

    // ---- one whose copies differ: the sync dialog ---------------------------------------------------
    await disconnect();
    await clickRow('Loop modes');
    await sleep(500);
    await ev(`(() => { const d = __t.doc(); d.name = 'Loop modes 2'; icapCommit(JSON.stringify(d)); return 1; })()`);
    await sleep(600);
    await clickRow(bandRig.name);                // (the pedal plays this one: no dialog on connecting)
    await sleep(500);
    await connect();
    await sleep(1500);
    check('connected: the pedal plays the rig open here, no dialog', !(await ev(`!!document.querySelector('.dialog')`)));
    await clickRow('Loop modes 2');
    const asked = await until(`__t.text('.dialog h3')`, 10000);
    check('one changed here since the pedal kept it, opened: asked', /newer/.test(asked || ''), String(asked));
    await b.shot('rigs-differ-dialog');
    await ev(`__t.click('.dialog .choice', 'Keep the newer')`);
    check('...Keep the newer: the pedal plays it', await settled(loop.id), JSON.stringify(await playing()));
    check('...and its copy there is this one', await until(`(async () => { const i = await __editorPedal.link.readInfo();
      const s = (await __editorPedal.link.savedRigs()).rigs.filter((x) => x.id === ${JSON.stringify(loop.id)});
      return s.length === 1 && s[0].name === 'Loop modes 2' && s[0].fingerprint === i.rig.fingerprint; })()`, 15000), JSON.stringify(await onPedal(loop.id)));

    // ---- Remove from pedal ------------------------------------------------------------------------
    await clickRow('My rig', '.item.off');
    check('Remove from pedal: off the pedal', await until(`__editorPedal.link.savedRigs().then((r) => !r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`));
    check('...still here, "Only here"', (await ev(`__t.order()`)).includes(mine.id) && await tagOf('My rig') === 'Only here');
    check('...a toast with Undo', /Removed/.test(await notice()) && /Undo/.test(await notice()), await notice());
    await undo();
    check('...Undo: on the pedal again', await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`));
    await sleep(300);
    check('...no mark', await tagOf('My rig') === '');

    // ---- Delete: both places ----------------------------------------------------------------------
    const pedalBefore = (await saved()).length;
    await clickRow('My rig', '.item.x');
    check('a row\'s Delete: gone from the pedal', await until(`__editorPedal.link.savedRigs().then((r) => !r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`));
    check('...and from here', await until(`!__t.order().includes(${JSON.stringify(mine.id)})`) && !(await rows()).some((x) => x.name === 'My rig'));
    check('...a toast with Undo', /Deleted/.test(await notice()) && /Undo/.test(await notice()), await notice());
    await undo();
    check('...Undo: back on the pedal', await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`) &&
          (await saved()).length === pedalBefore);
    check('...and here', await until(`__t.order().includes(${JSON.stringify(mine.id)})`) && await tagOf('My rig') === '');
    // The open one: the next opens and goes to the pedal; Undo brings it back to both.
    await menu('Delete this rig');
    check('Delete this rig (open, in both): another opens, the pedal plays that',
          await until(`__t.doc().editor.id !== ${JSON.stringify(loop.id)}`) && await settled((await open()).id));
    check('...gone from both', !(await ev(`__t.order()`)).includes(loop.id) && (await onPedal(loop.id)).length === 0);
    await undo();
    check('...Undo: open again, played, and kept on the pedal', await until(`__t.doc().editor.id === ${JSON.stringify(loop.id)}`) &&
          await settled(loop.id) && await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.filter((x) => x.id === ${JSON.stringify(loop.id)}).length === 1)`, 15000),
          JSON.stringify(await onPedal(loop.id)));
    check('...every transfer reached it', !/didn't reach/.test(await notice()), await notice());

    // ---- a full pedal -----------------------------------------------------------------------------
    await ev(`(() => { const L = __editorPedal.link; L.__save = L.saveRig;
      L.saveRig = async () => { const e = new Error('full'); e.code = 12; throw e; }; return 1; })()`);
    await menu('New rig');
    const made = await until(`__t.doc().name === 'My rig 2' && __t.doc().editor.id`, 5000);
    check('a full pedal: the rig opened still plays on it', await settled(made), JSON.stringify(await playing()));
    check('...the toast says to remove a rig from the pedal', await until(`/full/.test(__t.text('.notice')) && /Remove a rig from the pedal/.test(__t.text('.notice'))`, 10000), await notice());
    check('...its row: "Only here (the pedal is full)"', await tagOf('My rig 2') === 'Only here (the pedal is full)', JSON.stringify(await rows()));
    check('...and the menu says how to make room', /Remove from pedal makes room/.test(await ev(`__t.text('.menu .menunote')`)));
    await b.shot('rigs-full');
    await ev(`(() => { const L = __editorPedal.link; L.saveRig = L.__save; return 1; })()`);
    await clickRow('My rig', '.item.off');           // (room made)
    await until(`__editorPedal.link.savedRigs().then((r) => !r.rigs.some((x) => x.id === ${JSON.stringify(mine.id)}))`);
    check('...room made (Remove from pedal): the open rig kept there now', await until(`__editorPedal.link.savedRigs().then((r) => r.rigs.some((x) => x.id === ${JSON.stringify(made)}))`, 15000) &&
          await tagOf('My rig 2') === '');

    // ---- one on the pedal nothing here can read (an older firmware's): its error offers Delete ----------
    // My rig 2 kept on the pedal only (another opened, it deleted here while disconnected), then read
    // as a config no layout here knows.
    await clickRow('My rig');
    await settled(mine.id);
    await disconnect();
    await clickRow('My rig 2', '.item.x');
    await sleep(400);
    await menuClose();
    await connect();
    await sleep(1500);
    check('one only on the pedal again', await tagOf('My rig 2') === 'Only on the pedal', JSON.stringify(await rows()));
    await ev(`(() => { const L = __editorPedal.link; L.__read = L.readSavedRig;
      L.readSavedRig = async (s) => { const r = await L.__read(s); return { config: new Uint8Array(r.config.length).fill(7), program: r.program }; };
      return 1; })()`);
    await clickRow('My rig 2');
    check('...unreadable, opened: an error saying so, with Delete', await until(`/older firmware/.test(__t.text('.notice.bad')) &&
          [...document.querySelectorAll('.notice .btn')].some((b) => b.textContent === 'Delete')`, 10000), await notice());
    check('...nothing opened', (await ev(`__t.doc().name`)) === 'My rig');
    await ev(`__t.click('.notice .btn', 'Delete')`);
    check('...Delete: gone from the pedal', await until(`__editorPedal.link.savedRigs().then((r) => !r.rigs.some((x) => x.name === 'My rig 2'))`, 10000));
    check('...said, with Undo', /Deleted/.test(await notice()) && /Undo/.test(await notice()), await notice());
    check('...and from the list', !(await rows()).some((x) => x.name === 'My rig 2'), JSON.stringify(await rows()));
    await ev(`(() => { const L = __editorPedal.link; L.readSavedRig = L.__read; return 1; })()`);

    // ---- Disconnect: only the rigs here, no marks --------------------------------------------------
    await menuClose();
    await disconnect();
    r = await rows();
    check('disconnected: the rigs here alone, none marked', r.length === (await ev(`__t.order().length`)) && r.every((x) => x.tag === '' && !x.remove),
          JSON.stringify(r));
    await menuClose();
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

const srv = await server();
try {
  await run(`http://127.0.0.1:${srv.port}`);
} finally {
  srv.stop();
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);

function server() { return serve(ROOT); }
