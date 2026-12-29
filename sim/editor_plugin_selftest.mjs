// The editor in the "iCap'n" plugin's window (apple/PLUGIN.md), in a real browser with no
// hardware: the page told it's the plugin's (`window.icapPlugin`, as PluginViewController
// says), and a fake Web MIDI with the ports the plugin's MIDIBridge lists: CoreMIDI's first (a
// pedal, when one's plugged in), then the plugin's own engine ("iCap'n plugin"), each a
// simulated pedal on the page (the host engine, as the plugin's engine is). It checks:
//   - with only the plugin's engine, the editor connects to it on its own as it loads (no pedal
//     remembered, never Connect pressed), and syncs: its rig goes to the engine;
//   - with a pedal plugged in too, it connects to the pedal, though the engine was the last
//     pedal it connected to (a browser's editor goes back to the last one);
//   - Disconnect is kept: loading again doesn't connect;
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
    const remembered = await ev(`localStorage.getItem('icapn-pedal-id')`);
    check('...remembered as the last pedal', !!remembered, String(remembered));

    key = await load({ ports: [PEDAL, PLUGIN], plugin: true });
    check('the plugin, a pedal plugged in: the pedal, not the engine it last connected to', key === PEDAL, String(key));

    const disc = await ev(`(() => { const b = [...document.querySelectorAll('button')].find((e) => /disconnect/i.test(e.textContent + (e.title || '') + (e.getAttribute('aria-label') || ''))); if (!b) return 'no button'; b.click(); return 'ok'; })()`);
    await sleep(500);
    key = await load({ ports: [PEDAL, PLUGIN], plugin: true });
    check('the plugin, after Disconnect: loading again doesn\'t connect', disc === 'ok' && key === null, `${disc} ${key}`);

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
