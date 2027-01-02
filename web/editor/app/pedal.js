// A real pedal for the editor (PEDAL-CONNECT.md): the same surface the editor
// drives the simulator through (js_sim.nim's JsSim: switchDown/Up, encoderTurn,
// encoderDown/Up/Hold, setExpression, takeMidi, sendMidi, upload, link, onLeds,
// stop), over the pedal's SysEx protocol (SYSEX.md; the client is
// sim/pedal-link.mjs, which sim.bundle.js puts on the page as `IcapLink`).
// The transport is Web MIDI (Chrome, Edge); another (the iOS app's MIDI) can
// be passed in with the same shape as `webMidiTransport`'s.
//
//   const why = IcapPedal.available();         // {ok, reason, message}
//   const pedal = await IcapPedal.connect({ onLeds, onState, lastId });
//   pedal.info              INFO: uniqueId, firmware, programFormat, rig {id, version, fingerprint, edited}
//   pedal.board             the board descriptor (switches, jacks, display, ...)
//   pedal.switchDown(i) ... the inputs, pressed on the pedal (INPUT)
//   pedal.takeMidi()        MIDI the pedal sent since the last call (every port, from the stream; what
//                           it sends a MiniLab 3, as it comes out its USB port: its Controllers port)
//   pedal.link.subscribe(fn)   the stream's events, as the simulator's link gives them
//   await pedal.upload({program, config})      {ok, replies, error}; paced by the pedal's ACKs (its window)
//   await pedal.readRig()   {config (the blob, as text), program (bytes)}
//   pedal.savedRigs ...     the rigs it keeps (protocol 14; `info.savedRigs`): savedRigs(),
//                           readSavedRig(serial), saveRig({config, program}, {replace}), deleteSavedRig(serial)
//   pedal.stop()            let the pedal go: playing, unlocked, unsubscribed; no reconnecting
//
// Firmware: a pedal must run the firmware the editor carries (`firmware`, else
// the page's IcapFirmware: its description, fetched as it connects, and the
// image itself only for an update; sim/firmware.mjs). One
// that doesn't is adopted in state 'firmware' instead of 'connected': nothing
// is synced, subscribed or driven, and `pedal.firmware` says both sides'
// version and build, and whether it can update over SysEx. Never into
// another flash map (`layout`, SYSEX-DFU.md): a pedal on the first one is
// updated by hand, once (`firmware.pedal.layoutChanged`).
//
// Its screen, live (MIRROR.md): when the pedal runs the firmware the editor
// carries and the page has the mirror (IcapMirror, sim.bundle.js), `hasScreen`
// is true and the pedal's core1 runs on the host engine here, fed the stream
// the pedal sends: `attachScreen(imageData, canvasId)`, then `lcd.dirty` copies
// each new frame in, as the simulator's does; the canvas dims with the pedal's
// backlight (`backlight`, %). Without it `hasScreen` is false and `lcd.dirty`
// never turns true. `mirror: false` in the options: no mirror.
// It reconnects by itself: when its ports come back (unplugged and plugged in,
// rebooted after flashing) it finds the pedal with the same unique ID, takes up
// the stream, mode and screen again, and says 'connected' once more (the rig
// may have changed meanwhile: decide the sync again). Classic script (the
// editor's page) and CommonJS (node tests) both.
(function (root) {
  'use strict';

  const NAME = /icap'?n/i;            // the USB product "iCap'n" (csource/usb_descriptors.c)
  // Its second port, "iCap'n Controllers" (cable 1: the traffic of the controllers the rig plays,
  // CONTROLLERS.md): by its name, or as a system names a second port it has no name for ("... Port 2",
  // Linux's "... MIDI 2", Windows' "MIDIIN2 (...)" / "MIDIOUT2 (...)"). Never the one connected to.
  const CONTROLLERS_PORT = /controllers\b|\b(port|midi) 2$|^midi(in|out)\d+ \(/i;
  const isControllersPort = (name) => CONTROLLERS_PORT.test(name || '');
  const PLUGIN_PORT = /^iCap'n plugin$/;  // the "iCap'n" plugin's engine (apple/iCapnPlugin/PluginViewController.swift)
  const ID_KEY = 'icapn-pedal-id';    // the last pedal's unique ID, for reconnecting next time

  class PedalConnectError extends Error {
    // `reason`: 'no-webmidi', 'insecure', 'no-sysex', 'not-found', 'no-answer', 'no-firmware'.
    constructor(reason, message) { super(message); this.reason = reason; }
  }

  const MESSAGES = {
    'no-webmidi': "This browser can't talk to MIDI devices: connect with Chrome or Edge.",
    'insecure': 'Connecting needs the editor over https.',
    'no-sysex': "MIDI access wasn't allowed. Allow it for this site (in the address bar), then connect again.",
    'not-found': "No pedal found. Plug it in over USB, then connect again.",
    'no-answer': "The pedal didn't answer. Unplug it and plug it back in; if that doesn't help, its firmware may be too old.",
    'no-firmware': "Couldn't load what connecting needs. Check the internet connection, then connect again.",
  };
  const fail = (reason, extra) => new PedalConnectError(reason, MESSAGES[reason] + (extra ? ` (${extra})` : ''));

  // Can this browser connect at all? {ok, reason, message}.
  function available(env = root) {
    const nav = env.navigator;
    if (!nav || typeof nav.requestMIDIAccess !== 'function') return { ok: false, reason: 'no-webmidi', message: MESSAGES['no-webmidi'] };
    if (env.isSecureContext === false) return { ok: false, reason: 'insecure', message: MESSAGES.insecure };
    return { ok: true, reason: '', message: '' };
  }

  const storage = {
    get() { try { return root.localStorage?.getItem(ID_KEY) || ''; } catch { return ''; } },
    set(v) { try { root.localStorage?.setItem(ID_KEY, v); } catch { /* private mode */ } },
  };

  // A port of ours (`match`): by its name, or (the pedal's) by its maker: a browser may name the
  // Controllers port by its own name alone ("Controllers"), where macOS shows "iCap'n Controllers".
  const ownPort = (p, match = NAME) => match.test(p.name || '') ||
    (match === NAME && NAME.test(p.manufacturer || '') && isControllersPort(p.name));

  // ---- Web MIDI ------------------------------------------------------------------
  // A transport: `candidates()` lists the pedals that may be there ({key, name,
  // open(onMessage) -> {send(bytes), close()}}); `onChange(fn)` calls fn(key,
  // 'connected' | 'disconnected') as ports come and go.
  function webMidiTransport(access, { match = NAME } = {}) {
    const listeners = [];
    const ours = (p) => ownPort(p, match);
    access.onstatechange = (e) => {
      const p = e.port;
      if (!p || !ours(p)) return;
      for (const fn of listeners) fn(p.name, p.state);
    };
    return {
      candidates() {
        const live = (p) => ours(p) && p.state !== 'disconnected';
        const all = [...access.inputs.values(), ...access.outputs.values()].filter(live);
        const ins = all.filter((p) => p.type === 'input' && !isControllersPort(p.name));
        const outs = all.filter((p) => p.type === 'output' && !isControllersPort(p.name));
        // Its Controllers port, in and out (pedals in order, as their main ports).
        const ctlIns = all.filter((p) => p.type === 'input' && isControllersPort(p.name));
        const ctlOuts = all.filter((p) => p.type === 'output' && isControllersPort(p.name));
        // An output and the input of the same name are one pedal (two pedals
        // share a name: pair them in order).
        const used = new Set();
        return outs.flatMap((out, k) => {
          const inp = ins.find((i) => !used.has(i) && i.name === out.name) ?? ins.find((i) => !used.has(i));
          if (!inp) return [];
          used.add(inp);
          const ci = ctlIns[k], co = ctlOuts[k];
          return [{
            key: out.name, name: out.name,
            // The pedal's Controllers port, if it has one ({open(onMessage) -> {send, close, gone}}).
            controllers: ci && co ? {
              name: co.name,
              open(onMessage) {
                const handler = (m) => onMessage(m.data);
                let closed = false;
                ci.onmidimessage = handler;
                return {
                  send(bytes) { if (!closed && co.state !== 'disconnected') co.send(bytes); },
                  close() { closed = true; if (ci.onmidimessage === handler) ci.onmidimessage = null; },
                  gone() { return ci.state === 'disconnected' || co.state === 'disconnected'; },
                };
              },
            } : null,
            open(onMessage) {
              // (Another connection may have the port since: its handler stays.)
              const handler = (m) => onMessage(m.data);
              let closed = false;
              inp.onmidimessage = handler;
              return {
                send(bytes) { if (!closed && out.state !== 'disconnected') out.send(bytes); },
                close() { closed = true; if (inp.onmidimessage === handler) inp.onmidimessage = null; },
                gone() { return inp.state === 'disconnected' || out.state === 'disconnected'; },
              };
            },
          }];
        });
      },
      onChange(fn) { listeners.push(fn); },
      // The other ports (not a pedal's), by name, for passing a controller's MIDI to and from the
      // pedal (`setThru`): `othersOf`.
      others() { return othersOf(access, match); },
    };
  }

  // The pedal's own SysEx (F0 7D: the editor's link, the stream) and active sensing stay
  // where they are: never passed to or from another device.
  const ownMessage = (d) => (d[0] === 0xF0 && d[1] === 0x7D) || d[0] === 0xFE;

  // The ports of a MIDIAccess that aren't a pedal's (`match`), by name: {name, input, output,
  // open(onMessage) -> {send, close, gone}}. An input and an output of one name are one device.
  function othersOf(access, match = NAME) {
    const live = (p) => !ownPort(p, match) && p.state !== 'disconnected';
    const ins = [...access.inputs.values()].filter(live), outs = [...access.outputs.values()].filter(live);
    const names = [...new Set([...ins, ...outs].map((p) => p.name || ''))].filter((n) => n);
    return names.map((name) => {
      const inp = ins.find((p) => p.name === name), out = outs.find((p) => p.name === name);
      return {
        name, input: !!inp, output: !!out,
        open(onMessage) {
          const handler = (m) => onMessage(m.data);
          let closed = false;
          if (inp) inp.onmidimessage = handler;
          return {
            send(bytes) { if (!closed && out && out.state !== 'disconnected') out.send(bytes); },
            close() { closed = true; if (inp && inp.onmidimessage === handler) inp.onmidimessage = null; },
            gone() { return (inp && inp.state === 'disconnected') || (out && out.state === 'disconnected'); },
          };
        },
      };
    });
  }

  // Bytes as the messages in them (what the simulator sent comes as one run of bytes): each
  // whole, the ones cut short or with no status (running status, a stray byte) left out.
  function messagesOf(bytes) {
    const out = [];
    for (let i = 0; i < bytes.length;) {
      const st = bytes[i];
      if (st < 0x80 || st === 0xF7 || st === 0xF4 || st === 0xF5 || st === 0xF9 || st === 0xFD) { i++; continue; }
      if (st === 0xF0) {
        let e = i + 1;
        while (e < bytes.length && bytes[e] < 0x80) e++;
        if (e < bytes.length && bytes[e] === 0xF7) { out.push(Array.from(bytes.slice(i, e + 1))); e++; }
        i = e;                       // (cut short by another status: from that one on)
        continue;
      }
      const n = st >= 0xF8 || st === 0xF6 ? 1 : (st & 0xE0) === 0xC0 || st === 0xF1 || st === 0xF3 ? 2 : 3;
      let k = 1;
      while (k < n && i + k < bytes.length && bytes[i + k] < 0x80) k++;
      if (k === n) out.push(Array.from(bytes.slice(i, i + n)));
      i += k;
    }
    return out;
  }

  // Devices on this computer passed to and from what plays the rig (a "MIDI thru"): a connected
  // pedal (`Pedal.setThru`) or, with none, the editor's simulator (`LocalMidi`). `others()` lists
  // the devices (`othersOf`'s); what one sends goes to `deliver(bytes, ctl)`, a message at a time;
  // `send(bytes, ctl)` (one message or a run of them) goes to every device passed on that side (`ctl`
  // true: the rig's controllers, with the Controllers port; false: other gear, with the main port;
  // left out: all of them). `set(names, ctlNames)` says which are the controllers. Never the pedal's own
  // SysEx with the editor or active sensing; SysEx out only where `sysex()` says it may go. A device
  // that sends back what it was just sent (an echo, a loopback port: ECHO_MS) isn't heard again,
  // so nothing goes round and round.
  const ECHO_MS = 300;
  class Thru {
    constructor(others, deliver, { sysex = () => true, now = () => Date.now() } = {}) {
      this.others = others;
      this.deliver = deliver;
      this.sysex = sysex;
      this.now = now;
      this.open = new Map();       // name -> {port, ctl, sent: [[bytes as text, when]]}
    }

    ports() {
      return this.others().map((p) => ({ name: p.name, input: p.input, output: p.output, on: this.open.has(p.name) }));
    }

    // These, and no others (cheap to call often: only what changed opens or closes; ports that
    // went come back).
    set(names, ctlNames = names) {
      const want = new Set(names), ctl = new Set(ctlNames);
      for (const [n, t] of this.open) if (!want.has(n) || t.port.gone()) { t.port.close(); this.open.delete(n); }
      for (const [n, t] of this.open) t.ctl = ctl.has(n);
      for (const p of this.others()) {
        if (!want.has(p.name) || this.open.has(p.name)) continue;
        const t = { port: null, ctl: ctl.has(p.name), sent: [] };
        t.port = p.open((data) => { if (!ownMessage(data) && !this._echo(t, data)) this.deliver(data, t.ctl); });
        this.open.set(p.name, t);
      }
    }

    send(bytes, ctl) {
      if (!this.open.size) return;
      const at = this.now();
      for (const m of messagesOf(bytes)) {
        if (ownMessage(m) || (m[0] === 0xF0 && !this.sysex())) continue;
        const key = m.join();
        for (const t of this.open.values()) {
          if (ctl !== undefined && t.ctl !== ctl) continue;
          this._prune(t, at);
          if (t.sent.length < 256) t.sent.push([key, at]);
          try { t.port.send(m); } catch { /* (a port that went meanwhile, or refused it) */ }
        }
      }
    }

    _prune(t, at) {
      while (t.sent.length && at - t.sent[0][1] > ECHO_MS) t.sent.shift();
    }

    _echo(t, data) {
      if (!t.sent.length) return false;
      this._prune(t, this.now());
      const key = Array.from(data).join(), k = t.sent.findIndex((x) => x[0] === key);
      if (k < 0) return false;
      t.sent.splice(k, 1);
      return true;
    }
  }

  // MIDI devices on this computer for the editor's simulator, while no pedal's connected
  // (CONTROLLERS.md, "On the computer instead"): its own Web MIDI access, never asked for
  // unasked. `check()` (on load) takes it at once where it's already allowed (the permission
  // granted, or the app's MIDI, which asks nothing: `requestMIDIAccess.icapNoPrompt`), else says
  // 'ask'; `allow()` (a button) asks, without SysEx (a pedal's connection asks for its own). Then
  // `thruPorts()` and `setThru(names)` as a Pedal's, `send(bytes)` as `Thru`'s, what the devices send to
  // `onMessage(bytes)`. `state`: 'unknown' (not checked), 'checking', 'none' (no Web MIDI here:
  // `reason`, as `available`'s), 'ask', 'asking', 'denied', 'ready'. `onChange()` as it changes.
  class LocalMidi {
    constructor({ env = root, match = NAME, onMessage = null, onChange = null } = {}) {
      this.env = env;
      this.match = match;
      this.onMessage = onMessage;
      this.onChange = onChange;
      this.state = 'unknown';
      this.reason = '';
      this.access = null;
      this.thru = null;
    }

    _set(state) {
      if (this.state !== state) {
        this.state = state;
        try { this.onChange?.(state); } catch (e) { console.error(e); }   // (its state's its own, whatever that does)
      }
      return state;
    }

    async check() {
      if (this.state !== 'unknown') return this.state;
      const a = available(this.env);
      if (!a.ok) { this.reason = a.reason; return this._set('none'); }
      const nav = this.env.navigator;
      if (nav.requestMIDIAccess.icapNoPrompt) return this._open(true, false);
      this._set('checking');
      const query = async (sysex) => {
        try { return await nav.permissions.query({ name: 'midi', sysex }); } catch { return null; }
      };
      if ((await query(true))?.state === 'granted') return this._open(true, false);
      const plain = await query(false);
      if (plain?.state === 'granted') return this._open(false, false);
      if (plain) {
        // Allowed later in the browser's site settings: taken then.
        plain.onchange = () => {
          if (plain.state === 'granted' && (this.state === 'ask' || this.state === 'denied')) this._open(false, false);
          else if (plain.state === 'denied' && this.state === 'ask') this._set('denied');
          else if (plain.state === 'prompt' && this.state === 'denied') this._set('ask');
        };
      }
      return this._set(plain?.state === 'denied' ? 'denied' : 'ask');
    }

    allow() {
      if (this.state === 'ask' || this.state === 'denied') return this._open(false, true);
      return Promise.resolve(this.state);
    }

    async _open(sysex, asked) {
      this._set(asked ? 'asking' : 'checking');
      try {
        this.access = await this.env.navigator.requestMIDIAccess({ sysex });
      } catch {
        return this._set(asked ? 'denied' : 'ask');
      }
      this.thru = new Thru(() => othersOf(this.access, this.match), (d, ctl) => this.onMessage?.(Array.from(d), ctl),
                           { sysex: () => !!this.access.sysexEnabled });
      return this._set('ready');
    }

    thruPorts() { return this.thru ? this.thru.ports() : []; }
    setThru(names, ctlNames) { this.thru?.set(names, ctlNames); }
    send(bytes, ctl) { this.thru?.send(bytes, ctl); }
  }

  async function midiAccess(env = root) {
    const a = available(env);
    if (!a.ok) throw fail(a.reason);
    try {
      return await env.navigator.requestMIDIAccess({ sysex: true });
    } catch (e) {
      throw fail('no-sysex', e && e.name);
    }
  }

  // ---- the pedal ---------------------------------------------------------------------
  class Pedal {
    // Find a pedal and connect to it: the one with `uniqueId`, else the last
    // one (`lastId`, remembered), else the first that answers. Options:
    // onLeds(colors '#rrggbb'[]), onState('connected' | 'firmware' | 'lost' | 'closed', pedal),
    // onError(e) (an input or a setting the pedal refused), onTuner(open, pedal) (its
    // tuner opened or closed: TUNER.md), transport (else
    // Web MIDI), leaseS (the subscription's lease: 10), timeoutMs (a request's:
    // 1500), reconnect (true), IcapLink (else the page's).
    static async connect(options = {}) {
      const link = options.IcapLink ?? root.IcapLink;
      if (!link?.PedalLink) throw new Error('pedal.js needs IcapLink (sim.bundle.js) first');
      // (In the plugin, apple/PLUGIN.md, "One device": only its own engine, never a pedal plugged in.)
      const only = root.icapPlugin && !options.match ? { ...options, match: PLUGIN_PORT } : options;
      const transport = options.transport ?? webMidiTransport(await midiAccess(options.env ?? root), only);
      // What it's compared with, and the engine its screen runs on here: fetched now
      // if they weren't (an editor loads neither until a pedal's connected).
      let firmware = options.firmware;
      if (firmware === undefined) {
        try { firmware = await root.IcapFirmware?.load?.(); } catch (e) { throw fail('no-firmware', e && e.message); }
      }
      if (options.mirror !== false) await root.IcapMirror?.load?.().catch((e) => console.warn('pedal: no mirror:', e.message));
      const pedal = new Pedal(transport, link, { ...options, firmware: firmware ?? null });
      // (In the plugin, its engine is the one: no last pedal to look for.)
      const remembered = root.icapPlugin ? '' : storage.get();
      await pedal._find(options.uniqueId ?? options.lastId ?? remembered, !!options.uniqueId);
      return pedal;
    }

    constructor(transport, IcapLink, options) {
      this.transport = transport;
      this.L = IcapLink;
      this.onLeds = options.onLeds ?? null;
      this.onState = options.onState ?? null;
      this.onTuner = options.onTuner ?? null;
      this.onError = options.onError ?? ((e) => console.warn('pedal:', e.message));
      this.leaseS = options.leaseS ?? 10;
      this.timeoutMs = options.timeoutMs ?? 1500;
      this.tries = options.tries ?? 4;           // a request's sends before it fails (the link's)
      this.reconnect = options.reconnect ?? true;
      this.remember = options.remember ?? !options.transport;
      this.carried = options.firmware !== undefined ? options.firmware : (root.IcapFirmware?.get?.() ?? null);
                                   // ({version, build, slots, image(slot)}: the image, or a promise of it)
      this.firmware = null;        // {ok, pedal: {version, build, protocol, canUpdate}, editor: {version, build}}
      this.useMirror = options.mirror ?? true;   // its screen, live, when it can be (MIRROR.md)
      this.hasScreen = false;
      this.backlight = 100;
      this.home = true;            // its screen is home (EVENT 13; not yet said: home)
      this.mirror = null;
      this._image = null;
      this._canvas = '';
      const pedal = this;
      this.lcd = {
        _dirty: false,
        get dirty() {
          const f = pedal.mirror?.lcdFrame();
          if (f && pedal._image) { pedal._image.data.set(f); this._dirty = true; }
          return this._dirty;
        },
        set dirty(v) { this._dirty = v; },
      };
      this.state = 'closed';
      this.info = null;
      this.board = null;
      this.uniqueId = '';
      this.leds = [];
      this._midiOut = [];
      // The devices on this computer passed to and from the pedal (`setThru`).
      // With its Controllers port (CONTROLLERS.md, "Where it goes"): the rig's controllers to and
      // from there, other gear (a Helix over USB) to and from its main port; a pedal without one
      // (older firmware, a board with one port): all of them its USB port.
      this._thru = new Thru(() => this.transport.others?.() ?? [], (data, ctl) => {
        if (this.state === 'connected' && this._conn) (ctl ? (this._conn.ctl ?? this._conn) : this._conn).send(data);
      });
      this._listeners = new Set();
      this._conn = null;
      this._raw = null;            // the PedalLink of this connection
      this._mode = 'playing';
      this._screen = null;         // the SHOW in force, put back after a reconnect
      this._ledsPending = false;
      this._missed = 0;
      this._keepAlive = null;
      this._retry = null;          // the next look for it again (_scheduleRetry's, the only one)
      this._finding = false;       // a look in progress
      this._findAgain = false;     // ...and its ports came back meanwhile
      this._stopped = false;       // let go (close): never found again
      this._asking = null;         // the connections a look has open, asking who they are
      transport.onChange((key, state) => this._portChanged(key, state));
      // What the editor calls `link` on the simulator: the same calls, kept
      // across reconnects; subscribe adds a listener to the pedal's one stream.
      const self = this;
      this.link = {
        subscribe(fn) { self._listeners.add(fn); return Promise.resolve(); },
        unsubscribe(fn) { if (fn) self._listeners.delete(fn); else self._listeners.clear(); return Promise.resolve(); },
        setMode(mode) { self._mode = mode; return self._call((l) => l.setMode(mode)); },
        showScreen(s) { self._screen = s; return self._call((l) => l.showScreen(s)); },
        releaseScreen() { self._screen = null; return self._call((l) => l.releaseScreen()); },
        setPage(k) { return self._call((l) => l.setPage(k)); },
        applyGroup(id) { return self._call((l) => l.applyGroup(id)); },
        toggleGear(memory) { return self._call((l) => l.toggleGear(memory)); },
        readInfo() { return self._call((l) => l.readInfo()).then((i) => { if (i) self.info = i; return i; }); },
        readBoard() { return self._call((l) => l.readBoard()); },
        readSettings() { return self._call((l) => l.readSettings()); },
        writeSettings(s) { return self._call((l) => l.writeSettings(s)); },
        press(i) { return self._call((l) => l.press(i)); },
        release(i) { return self._call((l) => l.release(i)); },
        turn(n) { return self._call((l) => l.turn(n)); },
        push(d) { return self._call((l) => l.push(d)); },
        hold() { return self._call((l) => l.hold()); },
        move(j, f) { return self._call((l) => l.move(j, f)); },
        calibrate(j, on) { return self._call((l) => l.calibrate(j, on)); },
        get calibrating() { return self._raw?.calibrating ?? null; },
        upload(items) { return self.upload(items); },
        savedRigs() { return self._call((l) => l.savedRigs()); },
        readSavedRig(serial) { return self._call((l) => l.readSavedRig(serial)); },
        saveRig(rig, opts) { return self._call((l) => l.saveRig(rig, opts)); },
        deleteSavedRig(serial) { return self._call((l) => l.deleteSavedRig(serial)); },
      };
    }

    get connected() { return this.state === 'connected'; }

    // ---- the simulator's surface ----------------------------------------------------
    switchDown(i) { this._input((l) => l.press(i)); }
    switchUp(i) { this._input((l) => l.release(i)); }
    encoderDown() { this._input((l) => l.push(true)); }
    encoderUp() { this._input((l) => l.push(false)); }
    // What holding the push does, at once (an older pedal refuses it: let be).
    encoderHold() { this._input((l) => l.hold().catch((e) => { if (!(e instanceof this.L.PedalError)) throw e; })); }
    encoderTurn(dir = 1, steps = 1) { this._input((l) => l.turn(dir > 0 ? steps : -steps)); }
    setExpression(j, f) { this._input((l) => l.move(j, f)); }
    // MIDI the pedal sent (any port) since the last call, as bytes (`port` 1, the simulator's
    // Controllers port alone: none here, it's all in the one).
    takeMidi(port = 0) { if (port) return []; const m = this._midiOut; this._midiOut = []; return m; }
    // MIDI to the pedal, as if from USB (its page CC, ...).
    // `port` 1: on its Controllers port, if it has one (as a controller would).
    sendMidi(bytes, port = 0) {
      if (!this._conn) return false;
      ((port && this._conn.ctl) || this._conn).send(bytes);
      return true;
    }
    getLeds() { return this.leds.slice(); }
    start() {}
    bootFast() {}
    stop() { this.close(); }

    // ---- other devices passed to and from the pedal (a "MIDI thru") -----------------------------
    // A controller plugged into this computer rather than into the pedal (a MiniLab 3, an MPK): while
    // connected, everything it sends goes to the pedal and everything the pedal sends (but its own
    // SysEx with the editor) goes to it, as if it were plugged into the pedal's USB host
    // (CONTROLLERS.md; `Thru`: an echo isn't heard back). With no pedal, the editor passes them to
    // its simulator instead (`LocalMidi`). `thruPorts()`: [{name, input, output, on}]; `setThru(names)`: these, and no
    // others (cheap to call often: only what changed opens or closes; ports that went come back).
    thruPorts() { return this._thru.ports(); }
    setThru(names, ctlNames) { this._thru.set(names, ctlNames); }

    // Where its screen is drawn (an ImageData the page paints, its canvas's id).
    attachScreen(imageData, canvasId = '') {
      this._image = imageData;
      this._canvas = canvasId;
      this.lcd.dirty = true;
      if (this.mirror) this._image.data.set(this.mirror.fb());
      this._dim();
    }

    // The CSS filter its screen is drawn with: dimmed as its backlight is.
    screenFilter() {
      const b = this.backlight;
      return b >= 100 ? '' : `brightness(${b <= 0 ? 0 : (0.25 + 0.75 * b / 100).toFixed(2)})`;
    }

    _dim() {
      const c = this._canvas && root.document?.getElementById(this._canvas);
      if (c) c.style.filter = this.screenFilter();
    }

    // The mirror: the pedal's screen, live, on the host engine (same build only).
    // A pedal with no screen (the ESP32-S3 boards) or another chip's firmware has none to show.
    _startMirror(link) {
      this._stopMirror();
      const M = root.IcapMirror;
      if (!M || this.useMirror === false) return;
      if (this.board?.display?.present === false || this.info?.firmware?.foreign) return;
      try {
        this.mirror = M.create({ board: this.board?.name ?? '' });
        if (this._image) this._image.data.set(this.mirror.fb());
        this.mirror.attach(link, this.leaseS).catch((e) => this._err(e));
        this.hasScreen = true;
      } catch (e) {
        this.mirror = null;
        this.hasScreen = false;
        this.onError?.(e);
      }
    }

    _stopMirror() {
      if (this.mirror) this.mirror.stop();
      this.mirror = null;
    }

    // An error to tell of: not one from a link that's been let go (closed).
    _err(e) { if (!e?.closed) this.onError?.(e); }

    // Let the pedal go: back to playing, its screen unlocked, the stream
    // off; no reconnecting. An update in progress stops (its link closed).
    async close() {
      this.reconnect = false;
      this._stopped = true;
      clearTimeout(this._retry);
      this._retry = null;
      for (const c of this._asking ?? []) if (c !== this._conn) c.close();
      const l = this._raw;
      if (l && this.connected) {
        try { await l.setMode('playing'); await l.releaseScreen(); await l.unsubscribe(); } catch { /* gone */ }
      }
      this._drop('closed');
    }

    // ---- the rig ------------------------------------------------------------------------
    // What the pedal holds: {config: the config blob (bytes: its binary form,
    // config_io.nim), program: bytes}.
    async readRig() {
      const l = this._need();
      const config = await l.readConfig();
      const program = await l.readRules();
      return { config, program };
    }

    // Upload the config, then the program (either may be left out; an empty
    // program clears the pedal's; a program the pedal already holds isn't
    // sent: INFO's length and CRC say. A config's CRC can't say: the blob
    // ends in its own CRC-32, so every one's CRC is the same residue),
    // in INFO's chunks, as many ahead of their ACKs as its window says
    // (SYSEX.md, "An upload"; one at a time before protocol 7): a lost or
    // garbled one goes back to where the pedal is and carries on from there.
    // {ok, busy, replies, error}; busy: someone's using the pedal's menus, so
    // it waits (send it again once they're done). Then `info` is fresh (the
    // rig's new version: the fingerprint the editor computed).
    async upload({ program, config } = {}) {
      const L = this.L;
      const replies = [];
      let busy = false;
      try {
        const l = this._need();
        // (bytes: a config is binary; text would be garbled by an encoding)
        const enc = (x) => (x == null || x instanceof Uint8Array ? x : Uint8Array.from(x));
        program = enc(program);
        config = enc(config);
        const held = (x, h) => !!h && h.length === x.length && h.crc === L.crc32(x);
        if (config?.length) await this._item(l, L.TARGET_CONFIG, config, replies);
        if (program?.length) {
          if (!held(program, this.info?.rules)) await this._item(l, L.TARGET_RULES, program, replies);
        } else if (program && this.info?.rules?.length) replies.push(await this._ask(l, L.CMD.CLEAR, [L.TARGET_RULES]));
        this.info = await l.readInfo();
        return { ok: replies.every((r) => r.cmd === L.CMD.ACK), busy, replies };
      } catch (e) {
        busy = e instanceof L.PedalError && e.code === L.SE_BUSY;
        try { this.info = await this._need().readInfo(); } catch { /* gone */ }
        return { ok: false, busy, replies, error: e.message };
      }
    }

    // How DATA goes to this pedal: INFO's chunk and window (protocol 6: 256, one at a time).
    _pace() {
      return { chunk: this.info?.chunk || 256, window: this.info?.window || 1 };
    }

    async _item(l, target, bytes, replies) {
      const { CMD, num, getNum, crc32 } = this.L;
      const crc = crc32(bytes);
      const begin = await this._ask(l, CMD.BEGIN, [target, ...num(bytes.length, 5), ...num(crc, 5)]);
      replies.push(begin);
      if (begin.cmd !== CMD.ACK) throw new this.L.PedalError(begin.body[0], getNum(begin.body, 1, 5));
      const sent = await l.sendData(bytes, this._pace());
      replies.push(...sent.acks);
      let commit;
      try {
        commit = await this._ask(l, CMD.COMMIT, [], 1);
      } catch (e) {
        // Its answer lost: whether it took it shows in what it now holds.
        const info = await l.readInfo();
        const held = target === this.L.TARGET_RULES ? info.rules : info.config;
        if (held.length !== bytes.length || held.crc !== crc) throw e;
        commit = { cmd: CMD.ACK, seq: -1, body: [0, ...num(bytes.length, 5)] };
      }
      replies.push(commit);
      if (commit.cmd !== CMD.ACK) throw new this.L.PedalError(commit.body[0], getNum(commit.body, 1, 5));
    }

    // ---- updating its firmware (SYSEX-DFU.md) ----------------------------------------
    // To the firmware the editor carries: the image for the slot it isn't
    // running, over SysEx (target 6), in INFO's chunks and window (a pedal on
    // protocol 6, as the one before this: 256 bytes, one at a time), deflated
    // to a pedal on protocol 15 or later; then it restarts into it on trial and
    // is found again, now connected. Resolves {ok, error, stats}; a failure
    // leaves the pedal on the firmware it had (or on the updater, which then
    // goes back to it by itself unless an update finishes).
    // Slots of another size than the pedal's ("Growing the slots"): saved rigs
    // in the way of the new slot B are moved up first (ROOM: refused with
    // nothing moved if they don't fit); from slot A the new firmware goes to B
    // at its new place; from slot B the updater goes to A first, and the
    // firmware to B from it. A pedal whose bootloader came before this (or
    // protocol 14's firmware) never has its slots moved: by hand, once.
    // `onProgress(sent, total)` (each step its own: the updater, then the
    // firmware); `image` (tests): send this instead of the carried firmware's
    // slot image; `pace` (benches): {chunk, window} instead of INFO's;
    // `deflate`: false sends it as it is. The console gets how long it took
    // and how fast (`log`: console.log), to time a real pedal by.
    // stats: {bytes, sent, deflated, chunk, window, frames, resent, sendMs, totalMs, steps}.
    async update({ onProgress, image, pace, deflate = true, timeoutMs = 120_000, log = (m) => console.log(m) } = {}) {
      const fw = this.info?.firmware;
      const no = (error) => ({ ok: false, error });
      if (!this._raw || (this.state !== 'firmware' && this.state !== 'connected')) return no("The pedal isn't connected.");
      if (!fw?.canUpdate) return no("This pedal's firmware can't be updated over USB: update it by hand.");
      const of = this._firmwareOf(this.info).pedal;
      // Never into another flash map: the slots aren't where this firmware is linked for.
      if (of.layoutChanged) return no(LAYOUT_CHANGED);
      // Another chip's (ESP32-S3.md): the firmware this editor carries isn't for it.
      if (fw.foreign && !image) return no('This editor has no firmware for this pedal.');
      if (of.bootOld && !image) return no(BOOT_OLD);
      const t0 = Date.now();
      const steps = [];
      const total = (r) => ({ ...r, stats: { ...(steps.at(-1) ?? {}), steps, totalMs: Date.now() - t0 } });
      const load = async (what) => {
        try { return await what(); } catch (e) { throw Object.assign(new Error(`Couldn't load the firmware: ${e.message}`), { refused: true }); }
      };
      const slotSize = this.carried?.slotSize ?? 0;
      try {
        // Room made for slot B where this firmware has it: saved rigs in the way moved up.
        const l = this._raw, newB = 0x10000 + slotSize;
        if (!fw.updater && !image && this.info.protocol >= 15 && fw.bootVersion >= 2 && newB + slotSize > fw.floor) {
          log(`pedal: moving saved rigs up from below 0x${(newB + slotSize).toString(16)} to make room for the firmware`);
          clearInterval(this._keepAlive);
          this._keepAlive = null;
          try {
            await l.makeRoom(newB + slotSize);
          } catch (e) {
            if (e instanceof this.L.PedalError && e.code === this.L.SE_ROOM) return total(no(NO_ROOM));
            if (e instanceof this.L.PedalError) return total(no(`${UPDATE_REFUSED[e.code] ?? e.message} It still runs the firmware it had.`));
            return total(no(this._stopped ? STOPPED : STOPPED_QUIET));
          } finally {
            if (this.state === 'connected' && this._raw === l && !this._keepAlive) this._startKeepAlive();
          }
        }
        // The slot it isn't running; or the updater, part way through (an update
        // cut short, or the editor's own last step): the firmware into B, from it.
        if (fw.updater || image || !of.resize || fw.slot === 0) {
          const slot = fw.updater ? 1 : 1 - fw.slot;
          const bytes = image ?? await load(() => this.carried?.image?.(slot));
          if (!bytes?.length) return no('This editor has no firmware to send.');
          return total(await this._send(bytes, slot, { slotSize, deflate, pace, onProgress, timeoutMs, log, steps, want: this.carried?.build }));
        }
        // Slots of another size, from B: the updater into A, then the firmware into B from it.
        const updater = await load(() => this.carried.updaterImage());
        if (!updater?.length) return no('This editor has no firmware to send.');
        log('pedal: the slots change size: the updater first, into slot A');
        const first = await this._send(updater, 0, { slotSize, deflate, pace, onProgress, timeoutMs, log, steps, want: null });
        if (!first.ok) return total(first);
        if (!this.info?.firmware?.updater) return total(no("The pedal restarted on firmware this editor didn't send."));
        const bytes = await load(() => this.carried.image(1));
        return total(await this._send(bytes, 1, { slotSize, deflate, pace, onProgress, timeoutMs, log, steps, want: this.carried.build }));
      } catch (e) {
        return total(no(e.message));
      }
    }

    // One image into `slot`: BEGIN, DATA, COMMIT, then found again after its
    // restart (from `slot`, running `want`: else not ok).
    async _send(bytes, slot, { slotSize, deflate, pace, onProgress, timeoutMs, log, steps, want }) {
      const L = this.L;
      const no = (error) => ({ ok: false, error });
      const l = this._raw;
      const { CMD, crc32 } = L;
      const refusal = (code) => Object.assign(new Error(UPDATE_REFUSED[code] ?? `The pedal refused the firmware (${code}).`),
                                              { refused: true });
      const refused = (r) => refusal(r.body[0]);
      const protocol = this.info.protocol;
      const SEGMENT = 8192;
      const z = deflate && protocol >= 15 ? await L.deflateSegments(bytes, SEGMENT) : null;
      const sending = z ?? bytes;
      clearInterval(this._keepAlive);
      this._keepAlive = null;
      this._updating = true;
      pace = { ...this._pace(), ...pace };
      const stats = { bytes: bytes.length, sent: sending.length, deflated: !!z, ...pace, frames: 0, resent: 0, sendMs: 0, totalMs: 0 };
      steps.push(stats);
      const t0 = Date.now();
      const kb = (n) => (n / 1024).toFixed(0);
      try {
        const begin = await this._ask(l, CMD.BEGIN, L.firmwareBegin({
          length: sending.length, crc: crc32(sending), slotSize, deflated: !!z,
          rawLength: bytes.length, rawCrc: crc32(bytes), segment: z ? SEGMENT : 0 }, protocol));
        if (begin.cmd !== CMD.ACK) throw refused(begin);
        onProgress?.(0, sending.length);
        let sent, tenth = 1;
        const progress = (has, total) => {
          onProgress?.(has, total);
          if (has * 10 < tenth * total || has >= total) return;
          while (has * 10 >= tenth * total) tenth++;
          const s = (Date.now() - t0) / 1000;
          log(`pedal: firmware ${Math.floor(has * 100 / total)}%, ${kb(has)} KB in ${s.toFixed(1)} s (${(has / 1024 / Math.max(s, 0.001)).toFixed(1)} KB/s)`);
        };
        try {
          sent = await l.sendData(sending, { ...pace, onProgress: progress });
        } catch (e) {
          if (e instanceof L.PedalError) throw refusal(e.code);
          throw e;
        }
        Object.assign(stats, { frames: sent.frames, resent: sent.resent, sendMs: Date.now() - t0 });
        log(`pedal: firmware sent, ${kb(sending.length)} KB${z ? ` deflated (${kb(bytes.length)} KB)` : ''} in ` +
            `${(stats.sendMs / 1000).toFixed(1)} s (${(sending.length / 1024 / Math.max(stats.sendMs / 1000, 0.001)).toFixed(1)} KB/s): ` +
            `${sent.frames} DATA frames of ${pace.chunk} B, ${pace.window} in flight, ${sent.resent} sent again`);
        try {
          const c = await this._ask(l, CMD.COMMIT, [], 1);
          if (c.cmd !== CMD.ACK) throw refused(c);
        } catch (e) {
          if (e.refused) throw e;      // else its answer's lost: it may be restarting already
        }
        const done = await this._restarting(slot, want, timeoutMs);
        stats.totalMs = Date.now() - t0;
        log(`pedal: firmware update ${done.ok ? 'done' : 'ended'} in ${(stats.totalMs / 1000).toFixed(1)} s ` +
            `(sending ${(stats.sendMs / 1000).toFixed(1)} s, then the check, the restart and finding it again)`);
        return done;
      } catch (e) {
        stats.totalMs = Date.now() - t0;
        log(`pedal: firmware update stopped after ${(stats.totalMs / 1000).toFixed(1)} s: ${e.message}`);
        if (e.refused) return no(`${e.message} It still runs the firmware it had.`);
        if (this._stopped) return no(STOPPED);
        return no(STOPPED_QUIET);
      } finally {
        this._updating = false;
        // Still connected over the same link (it didn't restart): keep it alive again.
        if (this.state === 'connected' && this._raw === l && !this._keepAlive) this._startKeepAlive();
      }
    }

    // After COMMIT: it restarts into the new firmware, on trial, from `slot`.
    // Found again over the port it went away from (a USB pedal comes back as a
    // new port: _lost, then reconnecting), or asked over the same link (a radio
    // link, the simulator's). Answering from `slot`: updated (and connected, if
    // it's the build the editor carries). From the other slot, after it went
    // quiet: the new one didn't start, and the bootloader went back.
    async _restarting(slot, want, timeoutMs) {
      const end = Date.now() + timeoutMs;
      const was = this._conn;
      let quiet = false;
      const done = () => (this.state === 'connected' || !want ? { ok: true }
        : { ok: false, error: "The pedal restarted on firmware this editor didn't send." });
      while (Date.now() < end) {
        if (this._stopped) return { ok: false, error: STOPPED_RESTARTING };
        if (this.state === 'lost') quiet = true;
        if (this._conn !== was && (this.state === 'connected' || this.state === 'firmware')) {
          return this.info.firmware.slot === slot ? done() : this._reverted();     // found again (USB)
        }
        if (this._conn === was && (this.state === 'firmware' || this.state === 'connected')) {
          const l = this._raw, saved = [l.timeoutMs, l.tries];
          l.timeoutMs = 1000;
          l.tries = 1;
          let info = null;
          try { info = await l.readInfo(); } catch { quiet = true; }
          finally { [l.timeoutMs, l.tries] = saved; }
          if (info && info.firmware.slot === slot) {
            await this._adopt(this._conn, info);
            return done();
          }
          if (info && quiet) {
            await this._adopt(this._conn, info);
            return this._reverted();
          }
        }
        await new Promise((res) => setTimeout(res, 250));
      }
      return { ok: false, error: "The pedal didn't come back after the update. Unplug it and plug it back in." }
    }

    _reverted() {
      return { ok: false, error: "The new firmware didn't start, so the pedal went back to the one it had." };
    }

    // A request, asked again (up to `tries` times) when its answer is lost.
    async _ask(l, cmd, body, tries = 3) {
      for (let k = 1; ; k++) {
        try { return await l.request(cmd, body); } catch (e) { if (k >= tries || e.lost || l !== this._raw) throw e; }
      }
    }

    // ---- connecting -----------------------------------------------------------------
    _need() {
      if (!this._raw || !this.connected) throw new Error('the pedal is not connected');
      return this._raw;
    }

    // Open each candidate and ask who it is; keep the one wanted.
    // Let go meanwhile (close): every one asked stops, none is taken.
    async _find(wanted, only) {
      const found = [];
      const asking = this._asking = new Set();     // (close() closes these)
      try {
        for (const c of this.transport.candidates()) {
          if (this._stopped) break;
          const conn = this._open(c);
          asking.add(conn);
          try {
            const info = await conn.link.readInfo();
            found.push({ c, conn, info });
            if (wanted && info.uniqueId === wanted) break;
          } catch { conn.close(); }
        }
      } finally {
        if (this._asking === asking) this._asking = null;
      }
      if (this._stopped) { for (const f of found) f.conn.close(); return; }
      const pick = found.find((f) => f.info.uniqueId === wanted) ?? (only ? null : found[0]);
      for (const f of found) if (f !== pick) f.conn.close();
      if (!pick) {
        if (only && found.length) throw fail('not-found', 'not the pedal asked for');
        throw this.transport.candidates().length ? fail('no-answer') : fail('not-found');
      }
      try {
        await this._adopt(pick.conn, pick.info);
      } catch (e) {
        if (this._conn === pick.conn) this._drop(this.state);  // (half taken up: let it go)
        else pick.conn.close();
        throw e;
      }
    }

    _open(candidate) {
      let link = null;
      // What the pedal sends a MiniLab 3 (its screen, its pads' colors: CONTROLLERS.md) comes out
      // its USB port (its Controllers port, if it has one), as the MiniLab gets it: the editor's
      // drawing follows it (the stream carries no SysEx). Arturia's header: F0 00 20 6B 7F 42. The
      // devices passed (`setThru`) get what comes out there.
      const mine = () => this._conn?.key === candidate.key;
      const toControllers = (data) => {
        if (data.length > 6 && data[0] === 0xF0 && data[1] === 0x00 && data[2] === 0x20 && data[3] === 0x6B &&
            data[4] === 0x7F && data[5] === 0x42 && mine()) this._midiOut.push(...data);
        if (mine() && this.state === 'connected') this._thru.send(data, ctl ? true : undefined);
      };
      const ctl = candidate.controllers?.open(toControllers) ?? null;
      const conn = candidate.open((data) => {
        if (!ctl) toControllers(data);
        else if (mine() && this.state === 'connected') this._thru.send(data, false);   // (other gear: the main port's)
        if (link) link.receive(data);
      });
      link = new this.L.PedalLink((bytes) => conn.send(bytes), { timeoutMs: this.timeoutMs, tries: this.tries });
      // Closing it closes its link too: whatever was waiting on it stops, nothing more is sent.
      return { key: candidate.key, link, send: (b) => conn.send(b), ctl,
               close: () => { link.close(); conn.close(); ctl?.close(); }, gone: () => conn.gone?.() };
    }

    // Does it run the firmware the editor carries? A build of '00000000' isn't
    // a firmware image (the host engine): nothing to compare. Nor is another
    // chip's firmware (`foreign`, the ESP32-S3's: ESP32-S3.md), which the
    // editor can't carry or update: it works with the protocol, as it is.
    _firmwareOf(info) {
      const fw = info.firmware ?? {};
      const editor = this.carried ? { version: this.carried.version, build: this.carried.build } : null;
      const ok = !editor || !editor.build || fw.build === editor.build || fw.build === '00000000' || !!fw.foreign;
      // Its slots where the carried firmware's are (SYSEX-DFU.md): else by hand, once.
      const layoutChanged = !!fw.canUpdate && !fw.foreign && !!this.carried?.layout && (fw.layout ?? 0) !== this.carried.layout;
      // Slots of another size (SYSEX-DFU.md, "Growing the slots"): moved over
      // USB by a bootloader that can (version 2), else by hand, once.
      const size = this.carried?.slotSize ?? 0;
      const resize = !!fw.canUpdate && !fw.foreign && !fw.updater && !!size && !!fw.b?.size &&
        (fw.b.at !== 0x10000 + size || fw.b.size !== size);
      const bootOld = resize && (fw.bootVersion ?? 0) < 2;
      return {
        ok: ok && !fw.updater, editor,
        pedal: { version: fw.version, build: fw.build, protocol: info.protocol, layoutChanged, resize, bootOld,
                 updater: !!fw.updater,
                 canUpdate: !!fw.canUpdate && !fw.foreign && !!this.carried?.slots?.length && !layoutChanged && !bootOld },
      };
    }

    async _adopt(conn, info) {
      this._conn = conn;
      this._raw = conn.link;
      this.info = info;
      this.uniqueId = info.uniqueId;
      if (this.remember) storage.set(info.uniqueId);
      this.firmware = this._firmwareOf(info);
      if (!this.firmware.ok) {
        // Another firmware: hold the link (to update it), do nothing else.
        clearInterval(this._keepAlive);
        this._keepAlive = null;
        this.state = 'firmware';
        this.onState?.('firmware', this);
        return;
      }
      try { this.board = await conn.link.readBoard(); } catch { this.board = null; }
      if (this._raw !== conn.link) throw new Error('the pedal was let go');   // (closed meanwhile)
      this.leds = new Array(this.board?.switches?.length ?? 10).fill('#000000');
      this._midiOut = [];
      this._startMirror(conn.link);
      conn.link.onTuner = (open) => this.onTuner?.(open, this);   // its tuner opened or closed (TUNER.md)
      // The lease: the pedal lets go of an editor that goes quiet. Our own
      // keep-alive (HELLO, every third of it) also notices a pedal gone quiet.
      await conn.link.subscribe((e) => this._event(e), { leaseS: this.leaseS });
      clearInterval(conn.link._keepAlive);
      conn.link._keepAlive = null;
      if (this._mode !== 'playing') await conn.link.setMode(this._mode);
      if (this._screen) await conn.link.showScreen(this._screen);
      if (this._raw !== conn.link) throw new Error('the pedal was let go');
      this._startKeepAlive();
      this.state = 'connected';
      this.onState?.('connected', this);
    }

    _startKeepAlive() {
      this._missed = 0;
      clearInterval(this._keepAlive);
      this._keepAlive = this.leaseS > 0 ? setInterval(() => this._alive(), this.leaseS * 1000 / 3) : null;
    }

    async _alive() {
      const l = this._raw;
      if (this.state !== 'connected') return;
      this.mirror?.poll();
      try {
        const info = await l.readInfo();
        if (l === this._raw) { this.info = info; this._missed = 0; }
      } catch {
        if (l === this._raw && ++this._missed >= 2) this._lost();
      }
    }

    _drop(state) {
      this._stopMirror();
      if (state === 'closed') this.setThru([]);
      clearInterval(this._keepAlive);
      this._keepAlive = null;
      this._raw?.close();          // what's waiting on it stops: requests, an update's DATA
      this._conn?.close();
      this._conn = null;
      this._raw = null;
      const was = this.state;
      this.state = state;
      if (was !== state) this.onState?.(state, this);
    }

    _lost() {
      // (A pedal held for its firmware comes back too: updated by hand, it connects.)
      if (this.state !== 'connected' && this.state !== 'firmware') return;
      this._drop('lost');
      if (this.reconnect) this._scheduleRetry(1000);
    }

    _portChanged(key, state) {
      if (state === 'disconnected' && this._conn && (this._conn.key === key || this._conn.gone())) this._lost();
      else if (state === 'connected' && this.state === 'lost' && this.reconnect) this._scheduleRetry(300);
    }

    // Look for the same pedal again: soon after its ports come back, and every
    // few seconds while it's gone (a radio link has no ports to watch). One
    // look at a time: ports that come back during one look again after it.
    _scheduleRetry(ms) {
      clearTimeout(this._retry);
      this._retry = setTimeout(async () => {
        this._retry = null;
        if (this.state !== 'lost' || !this.reconnect) return;
        if (this._finding) { this._findAgain = true; return; }
        this._finding = true;
        this._findAgain = false;
        try { await this._find(this.uniqueId, true); } catch { /* not yet */ }
        this._finding = false;
        if (this.state === 'lost' && this.reconnect) this._scheduleRetry(this._findAgain ? 300 : 3000);
      }, ms);
    }

    // ---- the stream --------------------------------------------------------------------
    _event(e) {
      switch (e.type) {
        case 'led':
          if (e.index < this.leds.length && this.leds[e.index] !== e.color) {
            this.leds[e.index] = e.color;
            if (!this._ledsPending) {
              this._ledsPending = true;
              queueMicrotask(() => { this._ledsPending = false; this.onLeds?.(this.getLeds()); });
            }
          }
          break;
        case 'midi':
          if (e.dir === 'out') this._midiOut.push(...e.bytes);
          break;
        case 'config':
          if (this.info && e.rig) { this.info.rig.fingerprint = e.fingerprint; this.info.rig.edited = true; }
          break;
        case 'screen':
          this.home = e.home;
          break;
        case 'backlight':
          this.backlight = e.value;
          this._dim();
          break;
        case 'gap':
          this._resync();
          break;
      }
      for (const fn of this._listeners) {
        try { fn(e); } catch (err) { this.onError(err); }
      }
    }

    // Stream frames went missing (or came garbled): subscribe again, and the
    // pedal sends every light, jack, the page and the program's memories as
    // they are. (Switches and MIDI in the gap are gone: they were moments.)
    _resync() {
      if (!this.connected) return;
      if (this._resyncing) { this._resyncAgain = true; return; }   // (its first frame lost too)
      this._resyncing = true;
      const l = this._raw;
      setTimeout(async () => {
        try {
          do {
            this._resyncAgain = false;
            if (l !== this._raw) break;
            await l.subscribe((e) => this._event(e), { leaseS: this.leaseS });
            clearInterval(l._keepAlive);
            l._keepAlive = null;
          } while (this._resyncAgain);
        } catch (e) { this._err(e); }
        this._resyncing = false;
      }, 50);
    }

    // Inputs go one after another, each once it's answered: one sent again
    // (its answer lost) can't land after the next (a release before its press).
    _input(fn) {
      if (!this.connected) return;
      const l = this._raw;
      this._inputs = (this._inputs ?? Promise.resolve())
        .then(() => (l === this._raw ? fn(l) : undefined))
        .catch((e) => this._err(e));
    }

    _call(fn) {
      if (!this.connected) return Promise.reject(new Error('the pedal is not connected'));
      return fn(this._raw);
    }
  }

  const LAYOUT_CHANGED = "This update can't go over USB: update the pedal by hand, once. Its rig and settings stay.";
  const STOPPED = 'The update stopped: the pedal was disconnected. Connect it and update again.';
  const STOPPED_QUIET = 'The update stopped: the pedal stopped answering. Connect it and update again.';
  const BOOT_OLD = "This update can't go over USB: update the pedal by hand, once (its rig, settings and saved rigs " +
    'stay). After that, updates go over USB again.';
  const NO_ROOM = 'This firmware needs more room: delete a few saved rigs, then update again. Nothing was changed.';
  const STOPPED_RESTARTING = 'The pedal was disconnected while it restarted: connect it again to see how it went.';

  // NAK codes (SYSEX.md) as they apply to a firmware.
  const UPDATE_REFUSED = {
    2: 'The firmware arrived damaged, so the pedal kept the one it had.',
    4: "The firmware is too big for this pedal.",
    6: "That firmware isn't for this pedal's other slot.",
    7: "The pedal couldn't store the firmware (or it's still checking the last one: try again in a minute).",
    8: "This pedal can't be updated over USB.",
    13: NO_ROOM,
    14: BOOT_OLD,
    15: "The firmware the pedal runs wouldn't fit the new slots: update it to the one before this first.",
  };

  Pedal.available = available;
  Pedal.webMidiTransport = webMidiTransport;
  Pedal.LocalMidi = LocalMidi;
  Pedal.Thru = Thru;
  Pedal.messagesOf = messagesOf;
  Pedal.isControllersPort = isControllersPort;
  Pedal.PedalConnectError = PedalConnectError;
  Pedal.MESSAGES = MESSAGES;
  root.IcapPedal = Pedal;
  if (typeof module !== 'undefined' && module.exports) module.exports = Pedal;
})(globalThis);
