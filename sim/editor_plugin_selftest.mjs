// The editor in the "iCap'n" plugin's window (apple/PLUGIN.md), in a real browser with no
// hardware: the page told it's the plugin's (`window.icapPlugin`, as PluginViewController
// says), and a fake Web MIDI with the ports the plugin's MIDIBridge lists: CoreMIDI's first (a
// pedal, when one's plugged in), then the plugin's own engine ("iCap'n plugin"), each a
// simulated pedal on the page (the host engine, as the plugin's engine is). It checks:
//   - with only the plugin's engine, the editor connects to it on its own as it loads (no pedal
//     remembered, never Connect pressed), and syncs: its rig goes to the engine; its example
//     drawn for This device, with no device menu;
//   - with a pedal plugged in too, still its own engine: the plugin never edits a pedal (the
//     app does: apple/PLUGIN.md, "One device");
//   - no Disconnect (nothing of the connection in the bar while connected), and a Disconnect
//     remembered (from a browser) doesn't keep it from connecting;
//   - a browser's editor (no icapPlugin) doesn't connect on load to a pedal it never connected to.
//   node sim/editor_plugin_selftest.mjs
// Needs Google Chrome (CHROME=path to override) and the built editor and simulator
// (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launch_chrome } from './editor-harness.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// The fake Web MIDI: `__ports` (set before the page loads, by sessionStorage) names the ports, in
// order; each a simulated pedal with its own unique ID.
const SHIM = `(() => {
  const want = JSON.parse(sessionStorage.getItem('__ports') || '[]');
  if (sessionStorage.getItem('__plugin') === '1') window.icapPlugin = true;
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null };
  window.__fake = {};
  let made = false;
  function make() {
    made = true;
    want.forEach((name, k) => {
      const sim = new IcapSim({ imageData: new ImageData(240, 240), onLeds: () => {}, uniqueId: [73, 67, 65, 80, 48 + k, 48, 48, 48] });
      sim.bootFast();
      sim.start();
      const inp = { type: 'input', name, id: 'in-' + k, state: 'connected', onmidimessage: null };
      const out = { type: 'output', name, id: 'out-' + k, state: 'connected',
                    send(b) { if (this.state === 'connected') sim.sendMidi(Array.from(b)); } };
      sim._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
      setInterval(() => sim.takeMidi(), 4);
      access.inputs.set(inp.id, inp);
      access.outputs.set(out.id, out);
      window.__fake[name] = sim;
    });
  }
  Object.defineProperty(navigator, 'requestMIDIAccess',
    { configurable: true, value: async () => { if (!made) make(); return access; } });
  let P = null;
  Object.defineProperty(window, 'IcapPedal', { configurable: true, get: () => P, set(v) {
    P = v;
    const connect = v.connect;
    v.connect = async (o) => (window.__editorPedal = await connect.call(v, o));
  } });
})();`;

const PEDAL = "iCap'n MIDI Controller", PLUGIN = "iCap'n plugin";

async function main() {
  const srv = await serve(ROOT);
  const base = `http://127.0.0.1:${srv.port}`;
  const { proc, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-plugin-')));
  let id = 0;
  const pending = new Map();
  const errors = [];
  ws.addEventListener('message', (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text);
  });
  const send = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  const ev = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error');
    return r.result?.result?.value;
  };
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 800, height: 300, deviceScaleFactor: 1, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: SHIM });

  // Each load: the ports and whether it's the plugin, then the page, then what it connected to.
  const load = async ({ ports, plugin, query = '', fresh = false }) => {
    await send('Page.navigate', { url: `${base}/web/editor/app/?engine=host${query}` });
    await sleep(300);
    await ev(`${fresh ? 'localStorage.clear(); ' : ''}sessionStorage.setItem('__ports', ${JSON.stringify(JSON.stringify(ports))}); sessionStorage.setItem('__plugin', '${plugin ? 1 : 0}'); 1`);
    await send('Page.reload');
    if (fresh) {   // (the page before this one may have stored its rig after the clear: again, as this page)
      await sleep(300);
      await ev(`localStorage.clear(); 1`);
      await send('Page.reload');
    }
    let key = null;
    for (let t = 0; t < 60 && !key; t++) {
      await sleep(250);
      key = await ev(`(window.__editorPedal && window.__editorPedal.state === 'connected') ? window.__editorPedal._conn?.key ?? '?' : null`);
    }
    return key;
  };

  try {
    let key = await load({ ports: [PLUGIN], plugin: true, query: '&example', fresh: true });
    check('the plugin: connects to its engine on load', key === PLUGIN, String(key));
    await sleep(2500);
    const synced = await ev(`(async () => { const p = window.__editorPedal; const i = await p.link.readInfo(); return i.rig.fingerprint && i.rig.fingerprint !== '00000000' ? 'yes' : JSON.stringify(i.rig); })()`).catch((e) => e.message);
    check('...and its rig goes to the engine', synced === 'yes', String(synced));
    const dev = await ev(`JSON.stringify({ menu: !!document.querySelector('.devmenu'), body: !!document.querySelector('#left .pedal .sws'), start: !!document.querySelector('.startcard') })`).catch((e) => e.message);
    check('...its example drawn for This device, with no device menu (the plugin runs This device)', /"menu":false,"body":false/.test(dev), dev);
    // A rig made for hardware (from the app, over iCloud): its own device kept, the note saying so, a menu of it and This device.
    await ev(`(() => { const o = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + (o.current || o.order[0]);
      const d = JSON.parse(localStorage.getItem(k)); d.editor = { ...(d.editor || {}), board: { key: 'std10' } }; localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    key = await load({ ports: [PLUGIN], plugin: true });
    await sleep(1500);
    const hw = await ev(`JSON.stringify({ body: !!document.querySelector('#left .pedal .sws'), notice: document.querySelector('.notice')?.textContent ?? '',
      menu: [...document.querySelectorAll('.devmenu')].filter((m) => m.offsetParent).flatMap((m) => [...m.querySelectorAll('option')].map((o) => o.textContent)) })`);   // (the one shown: a short window's in its tab row)
    check('...a rig made for the STD10: drawn for it, the note with "Draw it for This device", its menu the STD10 and This device',
          /"body":true/.test(hw) && /drawn for the STD10; the plugin runs it as This device/.test(hw) && /Draw it for This device/.test(hw) &&
          /"menu":\["STD10","This device"\]/.test(hw), hw);
    await ev(`[...document.querySelectorAll('.notice button')].find((b) => /Draw it for This device/.test(b.textContent))?.click(); 1`);
    await sleep(500);
    check('...drawn for This device: no device menu, no switches', await ev(`!document.querySelector('.devmenu') && !document.querySelector('#left .pedal .sws')`));
    const remembered = await ev(`localStorage.getItem('icapn-pedal-id')`);
    check('...remembered as the last pedal', !!remembered, String(remembered));

    key = await load({ ports: [PEDAL, PLUGIN], plugin: true });
    check('the plugin, a pedal plugged in: still its own engine (the app edits a pedal: apple/PLUGIN.md, "One device")', key === PLUGIN, String(key));

    const bar = await ev(`({ disc: [...document.querySelectorAll('button')].some((e) => /disconnect/i.test(e.textContent + (e.title || '') + (e.getAttribute('aria-label') || ''))),
                             conn: !!document.querySelector('.bar .pedalconn, .bar .btn.connect') })`);
    check('the plugin, connected: no Disconnect, nothing of the connection in the bar', !bar.disc && !bar.conn, JSON.stringify(bar));
    await ev(`localStorage.setItem('icapn-pedal-off', '1'); 1`);
    key = await load({ ports: [PEDAL, PLUGIN], plugin: true });
    check('...a Disconnect remembered (from a browser): it connects all the same', key === PLUGIN, String(key));
    key = await load({ ports: [PEDAL], plugin: true });
    const re = await ev(`[...document.querySelectorAll('.bar .btn.connect')].map((b) => b.textContent).join()`);
    check('...its engine not there: Reconnect, never Connect a pedal', key === null && re === 'Reconnect', `${key} ${re}`);

    key = await load({ ports: [PEDAL], plugin: false, fresh: true });
    check('a browser: no pedal remembered, no connecting on load', key === null, String(key));
  } finally {
    check('no page errors', errors.length === 0, errors.slice(0, 3).join(' | '));
    ws.close(); proc.kill(); srv.stop();
  }
  console.log(failed ? `${failed} failed` : 'all passed');
  process.exitCode = failed ? 1 : 0;
  exitWhenIdle();
}

main();
