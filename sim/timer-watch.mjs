// The timers the editor's pedal code has running (web/editor/app/pedal.js,
// sim/pedal-link.mjs): for the selftests to check that nothing is left behind
// after an update or a connection fails, is abandoned or is let go. It wraps
// the global setTimeout/setInterval (pedal.js and pedal-link.mjs look them up
// as they call them) and keeps each timer whose caller is that code, with
// where it was made, until it fires (a timeout) or is cleared.
//
//   const timers = watchTimers();
//   ...
//   timers.pending()     // ['at PedalLink.sendData (.../pedal-link.mjs:461:31)', ...]
//   timers.stop()        // the globals as they were
const CODE = /[/\\](pedal\.js|pedal-link\.mjs):\d/;

export function watchTimers(code = CODE) {
  const live = new Map();
  const g = globalThis;
  const orig = { setTimeout: g.setTimeout, setInterval: g.setInterval, clearTimeout: g.clearTimeout, clearInterval: g.clearInterval };
  const where = () => new Error().stack.split('\n').slice(2).find((l) => code.test(l))?.trim() ?? null;
  g.setTimeout = function (fn, ms, ...args) {
    const at = typeof fn === 'function' ? where() : null;
    if (!at) return orig.setTimeout(fn, ms, ...args);
    const h = orig.setTimeout((...a) => { live.delete(h); fn(...a); }, ms, ...args);
    live.set(h, at);
    return h;
  };
  g.setInterval = function (fn, ms, ...args) {
    const h = orig.setInterval(fn, ms, ...args);
    const at = where();
    if (at) live.set(h, at);
    return h;
  };
  g.clearTimeout = (h) => { live.delete(h); orig.clearTimeout(h); };
  g.clearInterval = (h) => { live.delete(h); orig.clearInterval(h); };
  return {
    pending: () => [...live.values()],
    stop: () => Object.assign(g, orig),
  };
}
