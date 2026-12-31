// Web MIDI for the editor in the app (MIDIBridge.swift does the MIDI): the part of
// `navigator.requestMIDIAccess` pedal.js uses. Ports come and go as the bridge says
// (icapMidiPorts), messages come in through icapMidiIn, `send` goes out to the bridge.
(() => {
  if (navigator.requestMIDIAccess) return;
  const post = (m) => window.webkit.messageHandlers.icapMidi.postMessage(m);
  const access = { inputs: new Map(), outputs: new Map(), sysexEnabled: true, onstatechange: null };
  let ready = null;

  class Port {
    constructor(p) {
      this.id = p.id; this.name = p.name; this.type = p.type;
      this.manufacturer = ''; this.version = ''; this.state = 'connected'; this.connection = 'open';
      this.onmidimessage = null; this.onstatechange = null;
    }
    open() { return Promise.resolve(this); }
    close() { return Promise.resolve(this); }
    send(data) { if (this.type === 'output' && this.state === 'connected') post({ op: 'send', id: this.id, data: Array.from(data) }); }
    addEventListener(kind, fn) { if (kind === 'midimessage') this.onmidimessage = fn; }
    removeEventListener(kind, fn) { if (kind === 'midimessage' && this.onmidimessage === fn) this.onmidimessage = null; }
  }

  const changed = (port) => {
    const e = { port };
    try { if (access.onstatechange) access.onstatechange(e); } catch (err) { console.error(err); }
    try { if (port.onstatechange) port.onstatechange(e); } catch (err) { console.error(err); }
  };

  window.icapMidiPorts = (list) => {
    const seen = new Set();
    for (const p of list) {
      seen.add(p.id);
      const map = p.type === 'input' ? access.inputs : access.outputs;
      let port = map.get(p.id);
      if (!port) { port = new Port(p); map.set(p.id, port); changed(port); }
      else if (port.state !== 'connected') { port.state = 'connected'; port.name = p.name; changed(port); }
    }
    for (const map of [access.inputs, access.outputs]) {
      for (const [id, port] of map) {
        if (!seen.has(id) && port.state !== 'disconnected') { port.state = 'disconnected'; changed(port); }
      }
    }
    if (ready) { ready(access); ready = null; }
  };

  window.icapMidiIn = (batch) => {
    const now = performance.now();
    for (const [id, bytes] of batch) {
      const port = access.inputs.get(id);
      if (port && port.onmidimessage) {
        try { port.onmidimessage({ data: new Uint8Array(bytes), timeStamp: now, target: port }); } catch (err) { console.error(err); }
      }
    }
  };

  navigator.requestMIDIAccess = () => new Promise((resolve) => {
    if (access.inputs.size + access.outputs.size > 0) { resolve(access); return; }
    ready = resolve;
    post({ op: 'open' });
  });
  // CoreMIDI asks the owner nothing: the editor may take it as it loads (pedal.js's LocalMidi).
  navigator.requestMIDIAccess.icapNoPrompt = true;
})();
