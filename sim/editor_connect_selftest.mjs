// The editor connected to a pedal, end to end in a real browser with no
// hardware: headless Chrome opens the editor with a fake Web MIDI whose ports
// pipe to a second simulated pedal on the page (the "real" one), and drives
// it as a person would: Connect, the sync dialog and a choice, an edit made in
// the editor reaching the pedal (and "Sending…" meanwhile), the pedal's switch
// selecting it (the picker on: Select, not Play), the page tabs moving
// the pedal and its page the tabs, an edit in the pedal's own menus coming
// back, the pedal's own settings,
// unplugging (and back), then Disconnect and the simulator back. And a pedal
// on other firmware than the editor carries: held, nothing sent, the dialog.
//   node sim/editor_connect_selftest.mjs            both engines
//   ICAP_SIM_ENGINE=host node sim/editor_connect_selftest.mjs     one
// Needs Google Chrome (CHROME=path to override) and the built
// editor and simulator (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync, writeFileSync, readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launch_chrome } from './editor-harness.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const SHOTS = process.env.SHOTS ?? '';          // a folder for screenshots, if wanted
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// The fake Web MIDI, in the page before anything else: one pedal, a second
// IcapSim made when MIDI is first asked for; window.__pedal drives it.
const SHIM = `(() => {
  const NAME = "iCap'n MIDI Controller";
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null };
  let sim = null, inp = null, out = null;
  function make() {
    sim = window.__pedalSim = new IcapSim({ imageData: new ImageData(240, 240), onLeds: () => {}, board: window.__fakeBoard });
    sim.bootFast();
    sim.start();
    inp = { type: 'input', name: NAME, id: 'in-0', state: 'connected', onmidimessage: null };
    out = { type: 'output', name: NAME, id: 'out-0', state: 'connected',
            send(b) { if (this.state === 'connected') sim.sendMidi(Array.from(b)); } };
    sim._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
    // Its answers and stream leave as it's read; the rest of what it sends on USB comes out the port too.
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
  // A MiniLab 3 plugged into the computer: what it's sent, in window.__lab (its DIN THRU, never).
  window.__lab = [];
  window.__din = [];
  const labIn = { type: 'input', name: 'Minilab3 MIDI', id: 'in-lab', state: 'connected', onmidimessage: null };
  access.inputs.set(labIn.id, labIn);
  access.outputs.set('out-lab', { type: 'output', name: 'Minilab3 MIDI', id: 'out-lab', state: 'connected', send(b) { window.__lab.push(Array.from(b)); } });
  access.outputs.set('out-din', { type: 'output', name: 'Minilab3 DIN THRU', id: 'out-din', state: 'connected', send(b) { window.__din.push(Array.from(b)); } });
  window.__labIn = labIn;
  const set = (st) => { for (const p of [inp, out]) { p.state = st; access.onstatechange?.({ port: p }); } };
  window.__asks = [];               // (each time MIDI's asked for: never as the page loads)
  Object.defineProperty(navigator, 'requestMIDIAccess',
    { configurable: true, value: async (o) => { window.__asks.push(o); if (!sim) make(); return access; } });
  // Every simulator made (the editor's, and the fake pedal's): what the editor's are sent, in their __in.
  window.__sims = [];
  let S;
  Object.defineProperty(window, 'IcapSim', { configurable: true, get: () => S, set(v) {
    S = function (o) {
      const s = new v(o), send = s.sendMidi.bind(s);
      s.__in = [];
      s.__ctl = [];                  // (what it's sent on its Controllers port)
      s.sendMidi = (m = [], port = 0) => {
        if (s !== window.__pedalSim) (port ? s.__ctl : s.__in).push(Array.from(m));
        return send(m, port);
      };
      window.__sims.push(s);
      return s;
    };
    Object.assign(S, v);
  } });
  // The editor's simulator, the newest.
  window.__esim = () => window.__sims.filter((s) => s !== window.__pedalSim).at(-1);
  // The editor's connection, to ask the pedal what it holds (its own link's
  // answers go down the fake cable).
  let P = null;
  Object.defineProperty(window, 'IcapPedal', { configurable: true, get: () => P, set(v) {
    P = v;
    window.__uploads = [];
    const upload = v.prototype.upload;
    v.prototype.upload = async function (x) {
      const t = performance.now(), r = await upload.call(this, x);
      window.__uploads.push({ ok: r.ok, error: r.error, n: r.replies.length, ms: Math.round(performance.now() - t) });
      return r;
    };
    const connect = v.connect;
    v.connect = async (o) => {
      const p = window.__editorPedal = await connect.call(v, o);
      window.__ev = [];

      p.link.subscribe((e) => window.__ev.push(e));
      return p;
    };
  } });
  window.__pedal = { get sim() { if (!sim) make(); return sim; }, unplug: () => set('disconnected'), replug: () => set('connected') };
})();`;

const server = () => serve(ROOT);

async function browser() {
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-connect-')));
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
  return { send, evaluate, shot, errors, close: () => { ws.close(); chrome.kill(); } };
}

// In the page: what's on it, and clicking by text.
const H = `
  window.__t = {
    text: (s) => [...document.querySelectorAll(s)].map((e) => e.textContent.trim()).join(' | '),
    click(sel, words) {
      const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words));
      if (!b) return 'no ' + sel + ' ' + (words || '');
      b.click(); return 'ok';
    },
    doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
  }; 1`;

async function scenario(engine, base) {
  console.log(`-- ${engine}`);
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) {
      const v = await ev(js).catch(() => false);
      if (v || Date.now() > end) return v;
      await sleep(100);
    }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=${engine}` });
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    // Show the pedal's screen (hidden at first), so its place shows the note later.
    await b.send('Page.reload');
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    check('Connect is offered', await ev(`!document.querySelector('.btn.connect').disabled`));
    const docBefore = await ev(`__t.doc().name`);

    // No pedal: the MIDI devices on this computer are passed to and from the simulator (pedal.js:
    // LocalMidi), once MIDI's allowed (never asked for as the page loads).
    const labBox = `[...document.querySelectorAll('.rbody label.field')].find((l) => l.textContent.trim() === 'Minilab3 MIDI')`;
    const allowBtn = `[...document.querySelectorAll('.rbody button')].find((b) => b.textContent.trim() === 'Allow MIDI')`;
    const labCC = (cc, v) => `(__labIn.onmidimessage && __labIn.onmidimessage({ data: Uint8Array.from([0xB0, ${cc}, ${v}]) }), 1)`;
    const simHeard = (cc, v) => `(__esim()?.__ctl ?? []).some((m) => m[0] === 0xB0 && m[1] === ${cc} && m[2] === ${v})`;
    check('no MIDI asked for as the page loads', (await ev(`__asks.length`)) === 0, JSON.stringify(await ev(`__asks`)));
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    check('no pedal: Settings has the MIDI devices on this computer, and a button to allow MIDI',
          await until(`/MIDI devices on this computer/.test(__t.text('.rbody h4')) && !!${allowBtn}`, 4000) &&
          !(await ev(`!!${labBox}`)), await ev(`__t.text('.rbody').slice(0, 300)`));
    await ev(`${allowBtn}.click(); 1`);
    check('...allowed: asked once, without SysEx; the MiniLab listed (its DIN THRU not), not passed (not the rig\'s)',
          await until(`!!${labBox}`, 4000) && JSON.stringify(await ev(`__asks`)) === '[{"sysex":false}]' &&
          !(await ev(`${labBox}.querySelector('input').checked`)) && !/DIN THRU/.test(await ev(`__t.text('.rbody')`)) &&
          (await ev(`__labIn.onmidimessage === null`)), JSON.stringify(await ev(`__asks`)));
    await until(`!!__esim()`, 8000);
    await ev(`window.__lab.length = 0; __esim().switchDown(1); setTimeout(() => __esim().switchUp(1), 100); 1`);
    await sleep(600);
    check('...unticked: the simulator\'s MIDI doesn\'t reach it', (await ev(`__lab.length`)) === 0, JSON.stringify(await ev(`__lab.slice(0, 4)`)));
    await ev(`${labBox}.querySelector('input').click(); 1`);
    check('...ticked: passed, and kept so', await until(`__labIn.onmidimessage !== null`, 4000) &&
          /"Minilab3 MIDI":true/.test(await ev(`localStorage.getItem('icapn-thru')`)));
    await ev(`window.__lab.length = 0; __esim().switchDown(1); setTimeout(() => __esim().switchUp(1), 100); 1`);
    // (What the simulator sends on its Controllers port (CONTROLLERS.md, "Where it goes"), none of
    // what the rig sends its gear: the rig plays no controller, so nothing.)
    await sleep(600);
    check('...what the simulator sends its gear doesn\'t reach it (only its Controllers port does), nor its DIN THRU',
          !(await ev(`__lab.some((m) => (m[0] & 0xF0) === 0xB0 || m[0] === 0xF0)`)) &&
          (await ev(`__din.length`)) === 0, JSON.stringify(await ev(`__lab.slice(0, 6)`)));
    await ev(labCC(86, 70));
    check('...and what it sends reaches the simulator, on its Controllers port', await until(simHeard(86, 70), 3000) &&
          !(await ev(`__esim().__in.some((m) => m[1] === 86 && m[2] === 70)`)),
          JSON.stringify(await ev(`(__esim()?.__ctl ?? []).slice(-4)`)));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);   // (nothing selected: the log)
    check('...the MIDI log as ever (what the simulator sent)', await until(`/CC/.test(__t.text('.rbody .intro .log .lines'))`, 3000),
          await ev(`__t.text('.rbody').slice(0, 300)`));

    // The fake pedal boots as it came: connecting sends this rig, no questions.
    await ev(`__pedal.sim; 1`);
    await sleep(500);
    await ev(`__t.click('.btn.connect')`);
    const connected = await until(`!!document.querySelector('.pedalconn')`);
    check('connected', connected, await ev(`__t.text('.notice')`));
    check('a new pedal takes this rig, no dialog', await until(`/sent to the pedal/.test(__t.text('.notice'))`) &&
          !(await ev(`!!document.querySelector('.dialog')`)), await ev(`__t.text('.notice')`));
    // Its screen, live, in the simulator's place (MIRROR.md): the same pixels as the pedal's.
    const SAME = `(() => { const s = __pedal.sim; s.lcd.dirty; const a = s.lcd.data, cv = document.getElementById('screen');
      if (!cv || !__editorPedal.mirror || !__editorPedal.mirror.up) return false;
      const c = cv.getContext('2d').getImageData(0, 0, 240, 240).data; let d = 0;
      for (let i = 0; i < a.length; i += 4) if (a[i] !== c[i] || a[i + 1] !== c[i + 1] || a[i + 2] !== c[i + 2]) d++;
      return d === 0; })()`;
    check('its screen, live, where the simulator\'s was', await until(SAME, 15000) && !(await ev(`!!document.querySelector('.pedalscreen')`)),
          await ev(`JSON.stringify({ canvas: !!document.getElementById('screen'), mirror: __editorPedal.mirror && __editorPedal.mirror.state, why: __editorPedal.mirror && __editorPedal.mirror.why })`));
    await ev(`document.getElementById('screen').dispatchEvent(new WheelEvent('wheel', { deltaY: 100, bubbles: true, cancelable: true })); 1`);
    await sleep(400);
    check('...turned from here (the screen as its encoder), as the pedal shows it', await until(SAME, 8000));
    const rigId = await ev(`__t.doc().editor.id`);
    const synced = await until(`(async () => { const i = await __editorPedal.link.readInfo(); return i.rig.id === ${JSON.stringify(rigId)} && (__t.doc().editor.synced || []).includes(i.rig.fingerprint); })()`, 30000);
    if (!synced) console.log('  uploads:', JSON.stringify(await ev(`window.__uploads`)), await ev(`__t.text('.notice')`),
      await ev(`Object.keys(window).filter((k) => /^(pedal_|sync_|syncing)[a-z_]*_\\d+$/.test(k) && typeof window[k] !== 'function').map((k) => k + '=' + JSON.stringify(window[k]).slice(0, 60)).join(' ')`));
    check('the pedal has this rig, and the rig notes the sync', synced,
          JSON.stringify(await ev(`__editorPedal.link.readInfo().then((i) => ({ rig: i.rig, synced: __t.doc().editor.synced }))`)));
    { // The MiniLab ticked: passed to the pedal now, never the simulator too.
      check('connected: the device ticked is passed to the pedal', await until(`(__editorPedal.thruPorts().find((p) => p.name === 'Minilab3 MIDI') || {}).on === true`, 4000));
      await ev(`window.__ev.length = 0; ${labCC(87, 71)}`);
      check('...what it sends reaches the pedal, not the simulator', await until(`__ev.some((e) => e.type === 'midi' && e.dir === 'in' && e.bytes[1] === 87 && e.bytes[2] === 71)`, 4000) &&
            !(await ev(`__sims.some((s) => s !== __pedalSim && [...s.__in, ...s.__ctl].some((m) => m[1] === 87 && m[2] === 71))`)),
            JSON.stringify(await ev(`__ev.filter((e) => e.type === 'midi').slice(-4)`)) + ' ' +
            JSON.stringify(await ev(`__sims.map((s) => s === __pedalSim ? 'pedal' : s.__in.slice(-3))`)));
      await ev(`localStorage.removeItem('icapn-thru'); 1`);
      check('...the tick cleared: not passed', await until(`!(__editorPedal.thruPorts().find((p) => p.name === 'Minilab3 MIDI') || {}).on && __labIn.onmidimessage === null`, 4000));
    }
    await b.shot(`${engine}-connected`);

    // The pedal plays, always: a switch pressed there never selects here, in Select or Play
    // (so a rig can be tried on the pedal without losing one's place).
    const pedalPress = async (i) => { await ev(`__pedal.sim.switchDown(${i - 1}); setTimeout(() => __pedal.sim.switchUp(${i - 1}), 80); 1`); await sleep(400); };
    check('playing, never editing (MODE)', (await ev(`__editorPedal.link.readInfo().then((i) => i.mode)`)) === 'playing' && !(await ev(`__editorPedal.link.readInfo().then((i) => i.locked)`)));
    const sel = `document.querySelector('.rbody')?.dataset.sel ?? ''`;
    const pick = (on) => ev(`(() => { document.querySelector('.bar .seg .btn.' + (${on} ? 'pick' : 'play')).click(); return 1; })()`);
    await pick(false);                             // (Select at every load)
    await sleep(300);
    await pedalPress(5);
    await sleep(600);
    check('Play: a press there leaves the selection', !/Footswitch/.test(await ev(sel)), await ev(sel));
    await pick(true);
    await pedalPress(4);
    await sleep(600);
    check('the picker on (Select): a press on the pedal leaves the selection', !/Footswitch 4/.test(await ev(sel)), await ev(sel));
    check('...and it played there (its stream says so, not driven from here)',
          await ev(`__ev.some((e) => e.type === 'switch' && e.index === 3 && e.down && !e.driven)`));
    await pick(false);
    await pedalPress(5);
    await sleep(600);
    check('...the picker off again: nothing selected, and a press there selects nothing', (await ev(sel)) === '', await ev(sel));
    { // The MIDI log follows what the pedal sends, a press made there too (as its own log does).
      const LOG = `document.querySelector('.rbody .intro .log .lines')`;
      const log = () => ev(`(() => { const l = ${LOG}; return l ? { top: Math.round(l.scrollTop), max: l.scrollHeight - l.clientHeight, n: l.children.length } : null; })()`);
      for (let k = 0; k < 40 && ((await log())?.max ?? 0) <= 60; k++) await pedalPress(1);
      await ev(`(() => { const e = ${LOG}; e.scrollTop = 0; e.dispatchEvent(new Event('scroll')); return 1; })()`);
      await sleep(300);
      const up = await log();
      await pedalPress(1);
      await sleep(600);
      const l = await log();
      check('the MIDI log, scrolled up: a press on the pedal brings it back to the newest',
            up && up.top === 0 && up.max > 60 && l.top >= l.max - 2, JSON.stringify({ up, l }));
      if ((await log()).n % 2) await pedalPress(1);     // (the drive as it was: an even number of presses)
    }
    await pick(true);
    await pedalPress(5);
    await sleep(600);
    check('...nor with the log open', !/Footswitch 5/.test(await ev(sel)), await ev(sel));

    // The page tabs move the pedal (SysEx PAGE); its page moves the tabs.
    const lastPage = `(__ev.filter((e) => e.type === 'page').at(-1) || {}).page`;
    await ev(`[...document.querySelectorAll('.ptab')].find((e) => /Effects/.test(e.textContent)).click(); 1`);
    check('a page tab: the pedal goes there', await until(`${lastPage} === 1`, 5000), String(await ev(lastPage)));
    check('...and the editor shows it', /Effects/.test(await ev(`__t.text('.ptab.on')`)));
    await pedalPress(10);                              // its own "next page"
    check('its page, changed on it: the tabs follow', await until(`/Keys/.test(__t.text('.ptab.on'))`, 5000) && (await ev(lastPage)) === 2,
          await ev(`__t.text('.ptab.on')`));
    await ev(`[...document.querySelectorAll('.ptab')].find((e) => /Main/.test(e.textContent)).click(); 1`);
    check('...and back to the first from here', await until(`${lastPage} === 0`, 5000));

    // Play: a click on a group applies it on the pedal, on gear flips it (SysEx DO).
    await pick(false);
    const midiOut = `__ev.filter((e) => e.type === 'midi').length`;
    let m0 = await ev(midiOut);
    await ev(`document.querySelector('#left .pill[data-id="solo"]').click(); 1`);
    check('Play: a group clicked is applied on the pedal (its MIDI comes back, the rig is in it)',
          await until(`${midiOut} > ${m0} && !!document.querySelector('.pill[data-id="solo"] .dot.lit')`, 5000));
    const drv = await ev(`!!document.querySelector('.chip[data-id="drive"] .led.on')`);
    m0 = await ev(midiOut);
    await ev(`document.querySelector('#left .chip[data-id="drive"]').click(); 1`);
    check('...gear clicked: flipped on it', await until(`${midiOut} > ${m0} && !!document.querySelector('.chip[data-id="drive"] .led.on') === ${!drv}`, 5000));
    check('...nothing selected by either', (await ev(sel)) === '', await ev(sel));
    await pick(true);

    // The pedal's own settings, at the top of Settings, from its board.
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    const rows = await until(`__t.text('.rbody h4').includes('On this pedal') && __t.text('.rbody .field')`);
    const board = await ev(`__editorPedal.board`);
    check('its own settings, as its board has them', rows && /Brightness/.test(rows) &&
          /Wireless ID/.test(rows) === !!board.radio && !/Battery meter/.test(rows) &&   // (the battery meter's Screen's)
          /Thru: DIN/.test(rows) === !!board.din, String(rows) + ' ' + JSON.stringify({ radio: board.radio, din: board.din, battery: board.battery_adc }));

    // A MiniLab 3 on the computer (pedal.js setThru): listed; this rig names none, so not passed until checked.
    const thruOn = `(__editorPedal.thruPorts().find((p) => p.name === 'Minilab3 MIDI') || {}).on === true`;
    check('a MiniLab on the computer: listed in Settings (its DIN THRU, an output alone, not), not passed (not the rig\'s)',
          await until(`!!${labBox}`, 4000) && !(await ev(`${labBox}.querySelector('input').checked`)) && !(await ev(thruOn)) &&
          !/DIN THRU/.test(await ev(`__t.text('.rbody')`)), JSON.stringify(await ev(`__editorPedal.thruPorts()`)));
    await ev(`${labBox}.querySelector('input').click(); 1`);
    check('...checked: passed, and kept so', await until(thruOn, 4000) &&
          /"Minilab3 MIDI":true/.test(await ev(`localStorage.getItem('icapn-thru')`)));
    await ev(`window.__lab.length = 0; 1`);
    await ev(`window.__pedal.sim.switchDown(1)`); await sleep(100); await ev(`window.__pedal.sim.switchUp(1)`);
    check('...what the pedal sends reaches it (its own SysEx with the editor never, its DIN THRU nothing)',
          await until(`__lab.some((m) => (m[0] & 0xF0) === 0xB0)`, 4000) && !(await ev(`__lab.some((m) => m[0] === 0xF0 && m[1] === 0x7D)`)) &&
          (await ev(`__din.length`)) === 0, JSON.stringify(await ev(`__lab.slice(0, 6)`)));
    await ev(`${labBox}.querySelector('input').click(); 1`);
    check('...unchecked: not passed (the default again: nothing kept)', await until(`!(${thruOn}) && __labIn.onmidimessage === null`, 4000) &&
          !(await ev(`localStorage.getItem('icapn-thru')`)));

    // An edit here reaches the pedal: the home screen's switches (a rig setting).
    const fp0 = await ev(`__editorPedal.link.readInfo().then((i) => i.rig.fingerprint)`);
    await ev(`window.__sendingSeen = false; window.__sendingLook = setInterval(() => { if (document.querySelector('.sending')) __sendingSeen = true; }, 10); 1`);
    await ev(`(() => { const s = document.querySelector('#left .scr'); if (s) s.click(); else document.querySelector('#left .pedal').click(); return 1; })()`);
    await sleep(200);
    await ev(`[...document.querySelectorAll('.right .btn')].find((b) => b.textContent === 'Screen →')?.click(); 1`);
    check('Screen: the battery meter as its board has it (the pedal\'s own)', await until(`document.querySelector('.right .title')?.textContent === 'Screen'`, 3000) &&
          /Battery meter/.test(await ev(`__t.text('.rbody')`)) === board.battery_adc >= 0, await ev(`__t.text('.rbody').slice(0, 200)`));
    await ev(`(() => { const l = [...document.querySelectorAll('.rbody label.field')].find((l) => l.textContent.trim() === 'Footswitches'); l.querySelector('input').click(); return 1; })()`);
    const moved = await until(`__editorPedal.link.readInfo().then((i) => i.rig.fingerprint !== ${JSON.stringify(fp0)})`, 30000);
    check('an edit here goes to the pedal', moved);
    check('..."Sending…" while it goes, then not', await ev(`__sendingSeen`) && await until(`!document.querySelector('.sending')`, 5000));
    await ev(`clearInterval(__sendingLook); 1`);
    check('...and is noted in the rig', await until(`__editorPedal.link.readInfo().then((i) => (__t.doc().editor.synced || []).at(-1) === i.rig.fingerprint)`, 30000));
    // A setting of the pedal's own goes to it as a setting, not with the rig.
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await until(`document.querySelector('.right .title')?.textContent === 'Settings'`, 3000);
    await ev(`(() => { const l = [...document.querySelectorAll('.rbody label.field')].find((l) => /Brightness/.test(l.textContent)); l.querySelector('button.step[data-d="-1"]').dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })); window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })); return 1; })()`);
    check('its brightness, set from here', await until(`__editorPedal.link.readSettings().then((s) => s.brightness < 100 && s.brightness !== undefined)`),
          JSON.stringify(await ev(`__editorPedal.link.readSettings()`)));
    check('...its screen here dims with its backlight', await until(`/brightness/.test(document.getElementById('screen').style.filter)`),
          await ev(`document.getElementById('screen').style.filter + ' ' + __editorPedal.backlight`));

    // The hold button under its screen, over the cable: setup at once from
    // home (a gear), then back (an arrow), as the pedal's stream says.
    const holdBtn = `document.querySelector('.sim .enc [data-hold]')`;
    await ev(`document.querySelector('#left .scr').click(); 1`);       // (the Pedal's panel: its screen, the buttons under it)
    await until(`!!${holdBtn}`, 3000);
    const pressHold = `(${holdBtn}.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })),
      window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })), 1)`;
    check('its hold button: Settings, at home', (await ev(`${holdBtn}.title`)) === 'Settings' && await ev(`__editorPedal.home === true`));
    await ev(pressHold);
    check('...pressed: the pedal in setup, the button says Back', await until(`${holdBtn}.title === 'Back' && __editorPedal.home === false`, 4000));
    await ev(pressHold);
    check('...pressed again: home, Settings again', await until(`${holdBtn}.title === 'Settings' && __editorPedal.home === true`, 4000));

    // An edit in the pedal's own menus comes back.
    await sleep(400);
    const nUndo = await ev(`document.querySelectorAll('.notice').length`);
    const P = '__pedal.sim';
    const run = async (js, ms) => { await ev(`${js}; 1`); await sleep(ms); };
    await run(`${P}.encoderDown()`, 1700); await run(`${P}.encoderUp()`, 400);
    // Setup, open Rig, turn to its Footswitches (after Controls, Pages, Groups, MIDI Teach and
    // Palette) and toggle it (a rig setting).
    for (const [act, ms] of [['push', 0], ['turn', 0], ['turn', 0], ['turn', 0], ['turn', 0], ['turn', 0], ['push', 0]]) {
      if (act === 'push') { await run(`${P}.encoderDown()`, 100); await run(`${P}.encoderUp()`, 300); }
      else await run(`${P}.encoderTurn(1, 1)`, 300);
    }
    const taken = await until(`/Changed on the pedal/.test(__t.text('.notice'))`);
    if (!taken) console.log('  events:', JSON.stringify(await ev(`(window.__ev || []).filter((e) => e.type !== 'led' && e.type !== 'midi').slice(-12)`)));
    check('an edit on the pedal comes back here', taken && nUndo >= 0, await ev(`__t.text('.notice')`));
    for (let k = 0; k < 2; k++) {                     // out of its menus (Rig, Setup)
      await ev(`${P}.encoderDown(); setTimeout(() => ${P}.encoderUp(), 1700); 1`);
      await sleep(2200);
    }

    // Unplugged: looking for it; plugged back: connected, decided again.
    await ev(`__pedal.unplug(); 1`);
    check('unplugged: looking for it', await until(`/Looking/.test(__t.text('.pedalconn'))`));
    await ev(`__pedal.replug(); 1`);
    check('plugged back: connected again', await until(`!!document.querySelector('.pedalconn.connected')`, 10000));

    // Another rig while connected: the pedal's is in the editor's rigs as it
    // has it, so the new one goes to it, no questions.
    const rigs = `(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs'));
      return r.order.map((id) => ({ id, name: (JSON.parse(localStorage.getItem('icapn-rig:' + id)) || {}).name })); })()`;
    const pedalRig = () => ev(`__editorPedal.link.readInfo().then((i) => i.rig)`);
    const menu = async (item) => {
      await ev(`__t.click('.docname')`);
      await sleep(300);
      return ev(`__t.click('.menu .item', ${JSON.stringify(item)})`);
    };
    const first = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    await menu('New rig');
    await sleep(1500);
    check('a new rig while connected: no dialog', !(await ev(`!!document.querySelector('.dialog')`)), await ev(`__t.text('.dialog h3')`));
    const made = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    check('...it goes to the pedal', made.id !== first.id &&
          await until(`__editorPedal.link.readInfo().then((i) => i.rig.id === ${JSON.stringify(made.id)})`, 30000), JSON.stringify(await pedalRig()));
    check('...and the one before is still in the rigs', (await ev(rigs)).some((r) => r.id === first.id && r.name === first.name));

    // Deleted here while it's off: the pedal's rig is one the editor hasn't
    // got. Connecting asks; "Send, keep" sends this one and keeps the pedal's.
    await ev(`__t.click('.pedalconn button')`);
    await until(`!document.querySelector('.pedalconn')`);
    await menu('Delete this rig');
    await sleep(500);
    const open1 = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    check('deleted, disconnected: another rig opens', open1.id !== made.id && !(await ev(rigs)).some((r) => r.id === made.id));
    await ev(`__t.click('.btn.connect')`);
    const asked = await until(`__t.text('.dialog h3')`, 15000);
    check('connecting: the pedal has a rig this editor doesn\'t', /doesn/.test(asked || ''), String(asked));
    check('...three choices: send and keep it, open it, replace it',
          JSON.stringify(await ev(`[...document.querySelectorAll('.dialog .choice b')].map((e) => e.textContent)`)) ===
          JSON.stringify([`Send “${open1.name}”, keep “${made.name}”`, `Open “${made.name}”`, `Send “${open1.name}”, replace “${made.name}”`]),
          await ev(`__t.text('.dialog .choice b')`));
    await b.shot(`${engine}-dialog`);
    await ev(`__t.click('.dialog .choice', ', keep')`);
    await until(`!document.querySelector('.dialog')`);
    await sleep(500);
    const kept = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    check('send, keep: this rig stays open, as it was', kept.id === open1.id && kept.name === open1.name, JSON.stringify({ kept, open1 }));
    check('...it goes to the pedal', await until(`__editorPedal.link.readInfo().then((i) => i.rig.id === ${JSON.stringify(open1.id)})`, 30000),
          JSON.stringify(await pedalRig()));
    check('...and the pedal\'s is in the rigs, by its own id', (await ev(rigs)).some((r) => r.id === made.id), JSON.stringify(await ev(rigs)));

    // Again, and "Open": the pedal's opens here, the pedal untouched.
    await ev(`__t.click('.pedalconn button')`);
    await until(`!document.querySelector('.pedalconn')`);
    await menu('Delete this rig');
    await sleep(500);
    const open2 = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    const held = open1;                    // what the pedal has
    await ev(`__t.click('.btn.connect')`);
    check('connecting again: asked again', /doesn/.test(await until(`__t.text('.dialog h3')`, 15000) || ''));
    await ev(`__t.click('.dialog .choice', 'Open')`);
    await until(`!document.querySelector('.dialog')`);
    await sleep(800);
    const opened = await ev(`({ id: __t.doc().editor.id, name: __t.doc().name })`);
    const pedalNow = await pedalRig();
    check('open: the pedal\'s rig here, under its own id', opened.id === held.id && opened.name === held.name, JSON.stringify({ opened, held }));
    check('...the one open before still in the rigs', (await ev(rigs)).some((r) => r.id === open2.id && r.name === open2.name));
    check('...and the pedal untouched', pedalNow.id === held.id, JSON.stringify(pedalNow));

    // Deleting the pedal's rig while connected: the next goes, no questions.
    await menu('Delete this rig');
    await sleep(1500);
    const next = await ev(`({ id: __t.doc().editor.id })`);
    check('deleted while connected: no dialog, the next one goes', !(await ev(`!!document.querySelector('.dialog')`)) &&
          await until(`__editorPedal.link.readInfo().then((i) => i.rig.id === ${JSON.stringify(next.id)})`, 30000), JSON.stringify(await pedalRig()));

    // Disconnect: the simulator's back.
    await ev(`__t.click('.pedalconn button')`);
    check('disconnected: the simulator again', await until(`!document.querySelector('.pedalconn') && !!document.getElementById('screen') && !!document.querySelector('.btn.connect')`));
    await ev(`localStorage.setItem('icapn-thru', '{"Minilab3 MIDI":true}'); 1`);
    await until(`__labIn.onmidimessage !== null`, 4000);
    await ev(labCC(88, 72));
    check('...the device ticked passed to it again, not to the pedal let go', await until(simHeard(88, 72), 4000) &&
          (await ev(`__editorPedal.thruPorts().every((p) => !p.on)`)), JSON.stringify(await ev(`__editorPedal.thruPorts()`)));
    await ev(`localStorage.removeItem('icapn-thru'); 1`);
    check('the rigs kept are still there', (await ev(rigs)).some((r) => r.id === made.id) && docBefore !== '', JSON.stringify(await ev(rigs)));
    // Disconnected, then reloaded: it stays disconnected.
    await b.send('Page.reload');
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await sleep(2500);
    check('reloaded after Disconnect: not connected (though it knows the pedal)', !(await ev(`!!document.querySelector('.pedalconn')`)) &&
          !!(await ev(`!!document.querySelector('.btn.connect')`)) && !!(await ev(`localStorage.getItem('icapn-pedal-id')`)));
    console.log('  uploads:', JSON.stringify(await ev(`window.__uploads`)));
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

// The editor carrying another build than the pedal runs (as after the
// firmware changed): the dialog, both builds, nothing synced, the download,
// Update (its wiring: the pedal's update() stubbed here, to fail and then to
// succeed; sim/dfu_selftest.mjs runs real ones), and Disconnect.
async function firmware(base) {
  console.log('-- firmware');
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) {
      const v = await ev(js).catch(() => false);
      if (v || Date.now() > end) return v;
      await sleep(100);
    }
  };
  try {
    // (The emulator: the "pedal" runs the firmware image, with its build; the host engine has none.)
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=nemu` });
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    const real = await ev(`IcapFirmware.load().then((f) => f.build)`);
    await ev(`IcapFirmware.load().then((f) => { const o = { ...f, build: 'deadbeef' }; IcapFirmware.get = () => o; IcapFirmware.load = async () => o; return 1; })`);
    await ev(`__pedal.sim; 1`);
    await ev(`__t.click('.btn.connect')`);
    const shown = await until(`/firmware update/.test(__t.text('.dialog h3'))`, 30000);
    check('another firmware: the dialog', shown, await ev(`__t.text('.dialog') + ' // ' + __t.text('.notice')`));
    const words = await ev(`__t.text('.dialog')`);
    check('...both builds said', words.includes(real) && words.includes('deadbeef'), words);
    check('...the file, to update it by hand', /Download the firmware/.test(words), words);
    check('...and Update (it runs from a slot, behind the bootloader)', /Update the pedal/.test(words), words);
    check('...the header says so', /Needs an update/.test(await ev(`__t.text('.pedalconn')`)));
    check('...the simulator stays', await ev(`!!document.getElementById('screen')`));
    check('...nothing sent to it', (await ev(`window.__uploads.length`)) === 0, JSON.stringify(await ev(`window.__uploads`)));
    const file = await ev(`new Promise((res) => { const c = HTMLAnchorElement.prototype.click;
      HTMLAnchorElement.prototype.click = function () { HTMLAnchorElement.prototype.click = c; res({ name: this.download, href: this.href }); };
      __t.click('.dialog .choice', 'Download'); setTimeout(() => res(null), 10000); })
      .then((d) => d && fetch(d.href).then((r) => r.arrayBuffer()).then((u) => ({ name: d.name, size: u.byteLength })))`);
    check('...the download: the carried firmware, as a uf2', file?.name === `icaptain-${await ev(`IcapFirmware.get().version`)}-deadbeef.uf2` &&
          file?.size === readFileSync(join(HERE, 'icaptain-sim.uf2')).length, JSON.stringify(file));
    // Update, failing part way: the progress bar, then what happened.
    await ev(`(() => { const P = Object.getPrototypeOf(__editorPedal); P.update = function ({ onProgress }) {
      onProgress(0, 100); return new Promise((res) => setTimeout(() => { onProgress(40, 100);
        setTimeout(() => res({ ok: false, error: 'The update stopped: the pedal stopped answering.' }), 600); }, 300)); }; return 1; })()`);
    await ev(`__t.click('.dialog .choice', 'Update the pedal')`);
    check('Update: a progress bar', await until(`/Updating/.test(__t.text('.dialog h3')) && !!document.querySelector('.dialog .progress .bar')`, 3000));
    check('...at 40%', await until(`(document.querySelector('.dialog .progress .bar')?.getAttribute('style') || '').includes('width:40%')`, 3000));
    check('...failing: what happened, and that it runs the old one', await until(`/stopped answering/.test(__t.text('.dialog .error')) && /still runs the firmware it had/.test(__t.text('.dialog .error'))`, 5000),
          await ev(`__t.text('.dialog')`));
    await ev(`Object.getPrototypeOf(__editorPedal).update = () => new Promise((res) => setTimeout(() => res({ ok: true }), 300)); 1`);
    await ev(`__t.click('.dialog .choice', 'Update the pedal')`);
    check('...succeeding: the dialog closes, and says so', await until(`!document.querySelector('.dialog') && /firmware is updated/.test(__t.text('.notice'))`, 5000),
          await ev(`__t.text('.dialog') + ' // ' + __t.text('.notice')`));
    await ev(`__t.click('.pedalconn button')`);           // "Needs an update": the dialog again
    check('...(the header\'s button opens it again)', await until(`/firmware update/.test(__t.text('.dialog h3'))`, 3000));
    await ev(`__t.click('.dialog .btn.link', 'Disconnect')`);
    check('Disconnect: Connect again', await until(`!document.querySelector('.dialog') && !!document.querySelector('.btn.connect') && !document.querySelector('.pedalconn')`));
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

// A pedal on another board (the host engine as an ESP32-S3 SuperMini): connected, the
// rig (which names no device) drawn for it and kept so; disconnected, still drawn so.
async function device(base) {
  console.log('-- another board');
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(100); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=host` });
    await until(`typeof IcapPedal !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    const sws = `document.querySelectorAll('#left .sws .sw').length`;
    check('before: drawn as an STD10', await until(`${sws} === 10`, 5000), await ev(sws));
    await ev(`window.__fakeBoard = 's3_supermini'; 1`);
    await ev(`__t.click('.btn.connect')`);
    await until(`!!document.querySelector('.pedalconn')`, 20000);
    if (await ev(`!!document.querySelector('.dialog')`)) await ev(`__t.click('.dialog .choice')`);   // (whichever: the drawing's the point)
    check('connected to a SuperMini: drawn as one (six switches, no jacks or encoder, its name)',
          await until(`${sws} === 6 && !document.querySelector('#left .encctl') && /SuperMini/.test(__t.text('#left .devmenu'))`, 20000),
          JSON.stringify(await ev(`[${sws}, __t.text('#left .devmenu'), __t.text('.dialog'), __t.text('.notice')]`)));
    const kept = `(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)).editor?.board?.key ?? ''; })()`;
    check('...kept with the rig', await until(`${kept} === 's3_supermini'`, 5000), await ev(kept));
    await ev(`__t.click('.pedalconn button')`);
    await until(`!!document.querySelector('.btn.connect')`, 10000);
    check('disconnected: still drawn as the SuperMini', await until(`${sws} === 6`, 5000), await ev(sws));
    await ev(`(() => { const m = document.querySelector('#left .devmenu select'); m.value = 'std10'; m.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    await until(`${sws} === 10`, 5000);
    await ev(`__t.click('.btn.connect')`);
    await until(`!!document.querySelector('.pedalconn')`, 20000);
    if (await ev(`!!document.querySelector('.dialog')`)) await ev(`__t.click('.dialog .choice')`);
    check('a rig drawn for the STD10, the SuperMini connected: said, with a button, the drawing kept',
          await until(`/drawn for the STD10/.test(__t.text('.notice')) && /Draw it for the ESP32-S3 SuperMini/.test(__t.text('.notice')) && ${sws} === 10`, 20000),
          await ev(`__t.text('.notice')`));
    await ev(`__t.click('.notice button')`);
    check('...the button: drawn for the SuperMini', await until(`${sws} === 6 && ${kept} === 's3_supermini'`, 5000), await ev(sws));
    await ev(`__t.click('.pedalconn button')`);
    await until(`!!document.querySelector('.btn.connect')`, 10000);
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

const srv = await server();
try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e === 'js' ? 'nemu' : e, `http://127.0.0.1:${srv.port}`);
  if (!process.env.ICAP_SIM_ENGINE || process.env.ICAP_SIM_ENGINE === 'nemu') await firmware(`http://127.0.0.1:${srv.port}`);
  if (!process.env.ICAP_SIM_ENGINE || process.env.ICAP_SIM_ENGINE === 'host') await device(`http://127.0.0.1:${srv.port}`);
} finally {
  srv.stop();
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
