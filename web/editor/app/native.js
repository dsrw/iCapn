// Where the editor keeps what it stores (browser.nim's storage_get / storage_set / storage_drop). In
// a browser, this page's localStorage. In the app and the plugin (apple/: `window.icapRigSeed`,
// set by RigFolder.swift before the page starts) the rigs are files in the app's iCloud Drive
// folder, never this page's storage: the page is handed them all as it starts, keeps them here,
// sends each change to the app, and hears of changes made elsewhere (`icapRigsUpdate`) as the
// `storage` events another tab's would make. Rigs a page kept before (its localStorage) aren't
// read. Everything else (folded drawings, recent gear, the pedal's id) stays the page's own.
(() => {
  const local = {
    get: (k) => { try { return localStorage.getItem(k) || ''; } catch (e) { return ''; } },
    set: (k, v) => { try { localStorage.setItem(k, v); } catch (e) {} },
    drop: (k) => { try { localStorage.removeItem(k); } catch (e) {} },
  };
  const seed = window.icapRigSeed;
  if (!seed || !window.webkit || !window.webkit.messageHandlers.icapRigs) { window.icapStore = local; return; }
  const RIG = 'icapn-rig:', INDEX = 'icapn-rigs';
  const owns = (k) => k === INDEX || k.startsWith(RIG);
  const rigs = new Map(Object.entries(seed.rigs || {}));
  let index = seed.index || '';
  const post = (m) => window.webkit.messageHandlers.icapRigs.postMessage(m);
  window.icapRigsInCloud = !!seed.cloud;
  window.icapStore = {
    get: (k) => {
      if (!owns(k)) return local.get(k);
      if (k === INDEX) return index;
      return rigs.get(k.slice(RIG.length)) || '';
    },
    set: (k, v) => {
      if (!owns(k)) return local.set(k, v);
      if (k === INDEX) { if (v !== index) { index = v; post({ op: 'index', text: v }); } return; }
      const id = k.slice(RIG.length);
      if (rigs.get(id) === v) return;
      rigs.set(id, v);
      post({ op: 'put', id, text: v });
    },
    drop: (k) => {
      if (!owns(k)) return local.drop(k);
      if (!k.startsWith(RIG)) return;
      const id = k.slice(RIG.length);
      if (!rigs.has(id)) return;
      rigs.delete(id);
      post({ op: 'drop', id });
    },
  };
  // From the app: {rigs: {id: text, or null: gone}, index}: what changed elsewhere.
  window.icapRigsUpdate = (u) => {
    const keys = [];
    for (const [id, t] of Object.entries(u.rigs || {})) {
      if (t == null) rigs.delete(id); else rigs.set(id, t);
      keys.push(RIG + id);
    }
    if (u.index != null && u.index !== index) { index = u.index; keys.unshift(INDEX); }
    for (const key of keys) {
      try { window.dispatchEvent(new StorageEvent('storage', { key })); }
      catch (e) { const ev = new Event('storage'); ev.key = key; window.dispatchEvent(ev); }
    }
  };
})();

// The editor in the app (apple/, `window.icapNative` set by it), and what lets one editor draw
// into two documents: its own, and (in the app) the panel's, a window it opens whose web view
// the app puts in a native panel. main/native_app.nim moves its right side (`aside.right`) into
// that window after it draws, and Karax goes on updating it there: it's the same element. What the
// page looks up by selector, and listens for on `window`, it does in both (icapQ, icapById,
// icapListen); elsewhere (a browser) there's one document and these are the usual calls.
(() => {
  // In the app, the page reaches under a phone's notch and corners, its sections' backgrounds too; what's
  // in them clear of the notch (app.css: the left's gutters, icapNotch below).
  if (window.icapNative) {
    const vp = document.querySelector('meta[name="viewport"]');
    if (vp && !/viewport-fit/.test(vp.content)) vp.content += ', viewport-fit=cover';
  }
  const docs = () => (window.icapPanelDoc ? [document, window.icapPanelDoc] : [document]);
  const listeners = [];

  window.icapQ = (sel) => {
    for (const d of docs()) { const e = d.querySelector(sel); if (e) return e; }
    return null;
  };
  window.icapQAll = (sel) => docs().flatMap((d) => [...d.querySelectorAll(sel)]);
  window.icapById = (id) => {
    for (const d of docs()) { const e = d.getElementById(id); if (e) return e; }
    return null;
  };
  // The focused element: the panel's when it has the focus.
  window.icapActive = () => {
    const p = window.icapPanelDoc;
    if (p && p.hasFocus && p.hasFocus()) return p.activeElement;
    return document.activeElement;
  };
  window.icapListen = (kind, fn, opts) => {
    listeners.push([kind, fn, opts]);
    window.addEventListener(kind, fn, opts);
    if (window.icapPanelWin) window.icapPanelWin.addEventListener(kind, fn, opts);
  };
  window.icapForDocs = (fn) => docs().forEach(fn);
  // The text's size in the app (its base, times iOS's text size: EditorViewController.tellTextSize),
  // in both documents: the text only, the layout reflowing round it.
  let textSize = '';
  window.icapTextSize = (pct) => {
    textSize = `${pct}%`;
    docs().forEach((d) => { d.documentElement.style.webkitTextSizeAdjust = textSize; });
    if (window.icap_app_redraw) window.icap_app_redraw();
  };
  // The notch's inset at the side it's at (EditorViewController.tellNotch; app.css's gutters).
  window.icapNotch = (l, r) => {
    document.documentElement.style.setProperty('--notch-l', `${l}px`);
    document.documentElement.style.setProperty('--notch-r', `${r}px`);
  };
  window.icapTextSizeOn = (d) => { if (textSize) d.documentElement.style.webkitTextSizeAdjust = textSize; };
  // The panel's over the pedal: a narrow window, or in the app, a sheet (the app says).
  window.icapNarrow = () => (window.icapNative ? !!window.icapNative.compact
    : window.matchMedia('(max-width: 820px)').matches);
  // An open menu kept inside the window: moved left as far as it runs past the right edge
  // (a narrow window's ⚠, the rig's), never past the left.
  window.icapClampMenus = () => {
    for (const m of window.icapQAll('.menu')) {
      m.style.translate = '';
      const r = m.getBoundingClientRect(), w = m.ownerDocument.defaultView.innerWidth;
      const over = r.right - (w - 8);
      if (over > 0) m.style.translate = `${-Math.min(over, Math.max(0, r.left - 8))}px 0`;
    }
  };
  // The left's top bar on one row while all of it fits (at its natural size: the rig's name
  // whole), else two (`data-rows="2"`, app.css): the panel's button at the first row's right
  // end either way, never wrapped with the rest (flex wraps the last first: it would be).
  window.icapBarRows = () => {
    const bar = document.querySelector('#left>.bar');
    if (!bar) return;
    const start = bar.querySelector(':scope>.barstart'), end = bar.querySelector(':scope>.barend');
    const pb = bar.querySelector(':scope>.panelbtn');
    if (!start || !end) return;
    const cs = getComputedStyle(bar), gap = parseFloat(cs.columnGap) || 0;
    const natural = (el) => {     // (its one-row width: the rig's name whole)
      const was = el.style.cssText;
      el.style.flex = 'none'; el.style.width = 'max-content'; el.style.flexWrap = 'nowrap';
      const w = el.getBoundingClientRect().width;
      el.style.cssText = was;
      return w;
    };
    // As it narrows: "iCap'n" goes first, then the rig's name gives way (down to its least),
    // then the bar takes two rows (the first: the start and the panel's button; "iCap'n"
    // back if it fits there).
    const hid = bar.dataset.brand === 'off';
    if (hid) delete bar.dataset.brand;              // (measured as shown)
    const brand = start.querySelector(':scope>.brand');
    const bw = brand && brand.offsetWidth > 0 ? brand.getBoundingClientRect().width + gap : 0;
    const rig = start.querySelector(':scope>.menuwrap.rig');
    const rw = rig ? natural(rig) - Math.min(natural(rig), parseFloat(getComputedStyle(rig).minWidth) || 0) : 0;
    const pbw = pb && pb.offsetWidth > 0 ? gap + pb.offsetWidth : 0;
    const first = natural(start) + pbw;
    const need = first + gap + natural(end);
    const room = bar.clientWidth - parseFloat(cs.paddingLeft) - parseFloat(cs.paddingRight) + 0.5;
    const two = need - bw - rw > room;
    const nobrand = two ? first > room : need > room;
    if (nobrand) bar.dataset.brand = 'off';
    if ((bar.dataset.rows === '2') !== two) { if (two) bar.dataset.rows = '2'; else delete bar.dataset.rows; }
  };
  if (window.ResizeObserver) {      // (the window, the panel beside it: the bar's width changes without a render)
    let seen = null;
    const ro = new ResizeObserver(() => window.icapBarRows());
    new MutationObserver(() => { const l = document.getElementById('left'); if (l && l !== seen) { if (seen) ro.unobserve(seen); seen = l; ro.observe(l); } })
      .observe(document.documentElement, { childList: true, subtree: true });
  }
  // A pick made: the button it was made from (`data-pk`, in the panel) brought into sight,
  // focused, and lit a moment, so it's clear what was set.
  window.icapFocusPicked = (key) => {
    const el = window.icapQAll('[data-pk]').find((e) => e.dataset.pk === key);
    if (!el) return;
    el.scrollIntoView({ block: 'center' });
    el.focus({ preventScroll: true });
    // (a narrow window's panel coming back is hidden till it has slid in: focused then)
    setTimeout(() => { if (el.isConnected && el.ownerDocument.activeElement !== el) { el.scrollIntoView({ block: 'center' }); el.focus({ preventScroll: true }); } }, 260);
    el.classList.remove('justpicked'); void el.offsetWidth; el.classList.add('justpicked');
    setTimeout(() => el.classList.remove('justpicked'), 1600);
  };
  // What the app's bars and sheet cover at the bottom (EditorViewController's tellBelow): as much room
  // at the end of the left (app.css `--below`, its height sliding), and the lines drawn again now and
  // once it's slid, their drawing sized to the left (it would keep the left as long as it was).
  let belowTimer = 0;
  window.icapBelow = (px) => {
    document.documentElement.style.setProperty('--below', `${px}px`);
    const again = () => window.icap_app_redraw && window.icap_app_redraw();
    again();
    clearTimeout(belowTimer);
    belowTimer = setTimeout(again, 300);
  };
  // A short window (a plugin's in a host, a phone on its side): 450px is `short_window()`'s.
  window.icapShort = () => window.matchMedia('(max-height: 450px)').matches;
  // There, the left's section shown (`.band.on`) scaled to fit the window's height, its drawing
  // (`.fit`: the pedal, its screen, a controller) at least half size; elsewhere, as drawn.
  window.icapFitShort = (on) => {
    const left = document.getElementById('left');
    for (const el of document.querySelectorAll('#left .fit')) {
      // Scaled, it's laid out wider (`width`), which can make it shorter (a controller's
      // knobs and pads reflow): measured again till it settles, not on the next redraw.
      for (let pass = 0; pass < 4; pass++) {
        const z = on && el.closest('.band.on') ? Number(el.dataset.z || 1) : 1;
        let want = 1;
        if (on && el.closest('.band.on') && left) {
          const r = el.getBoundingClientRect(), natural = r.height / z;
          const room = left.getBoundingClientRect().bottom - (r.top + left.scrollTop) - 8;
          want = Math.max(0.5, Math.min(1, room / Math.max(1, natural)));
        }
        // (a little bigger left be, against churn; smaller always: else it runs past the window)
        if (want >= z && want - z < 0.01 && (want !== 1 || !el.dataset.z)) break;
        if (want === 1) { delete el.dataset.z; el.style.transform = el.style.transformOrigin = el.style.marginBottom = el.style.width = ''; break; }
        el.dataset.z = String(want);
        const natural = el.getBoundingClientRect().height / z;
        el.style.transformOrigin = 'top left';
        el.style.transform = `scale(${want})`;
        el.style.width = `${100 / want}%`;
        el.style.marginBottom = `${-(1 - want) * natural}px`;
      }
    }
  };

  // A MIDI log (`.log .lines`, newest at the bottom) at its bottom stays there; scrolled up,
  // it stays put till `snap` (the pedal sent something, as on the pedal) brings it back down.
  window.icapLogsFollow = (snap) => {
    for (const el of window.icapQAll('.log .lines')) {
      if (!el.icapFollow) {
        el.icapFollow = { stuck: true };
        el.addEventListener('scroll', () => {
          el.icapFollow.stuck = el.scrollTop + el.clientHeight >= el.scrollHeight - 4;
        }, { passive: true });
      }
      if (snap) el.icapFollow.stuck = true;
      if (el.icapFollow.stuck && el.scrollTop + el.clientHeight < el.scrollHeight) el.scrollTop = el.scrollHeight;
    }
  };

  // ---- the panel's window ----------------------------------------------------------
  let opening = false;
  // Karax finds the page's children by their place among their siblings (a removal, an
  // insertion): a hidden stand-in keeps the right side's place in the page.
  const move = (aside) => {
    if (aside.parentNode && aside.ownerDocument === document) {
      const stand = document.createElement('aside');
      stand.className = 'right-stand-in';
      stand.hidden = true;
      aside.parentNode.replaceChild(stand, aside);
    }
    window.icapPanelDoc.body.appendChild(aside);
  };
  // The right side into the panel's window (opened the first time), and back if it's gone.
  window.icapPanelAttach = (aside) => {
    if (!window.icapNative || !aside) return;
    const w = window.icapPanelWin;
    if (w && !w.closed && window.icapPanelDoc && w.document.readyState === 'complete') {
      if (aside.ownerDocument !== window.icapPanelDoc || aside.parentNode !== window.icapPanelDoc.body) move(aside);
      return;
    }
    if (opening) return;
    opening = true;
    const win = window.open(new URL('panel.html', location.href).href, 'icapn-panel');
    if (!win) { opening = false; return; }
    const ready = () => {
      // (A new window has an about:blank first, already complete: wait for panel.html's.)
      let here = false;
      try { here = win.document.URL.endsWith('panel.html') && win.document.readyState === 'complete' && !!win.document.body; } catch {}
      if (!here) { setTimeout(ready, 20); return; }
      window.icapPanelWin = win;
      window.icapPanelDoc = win.document;
      win.document.documentElement.className = document.documentElement.className + ' panel-doc';
      window.icapTextSizeOn(win.document);
      for (const [kind, fn, opts] of listeners) win.addEventListener(kind, fn, opts);
      win.addEventListener('pagehide', () => { window.icapPanelWin = null; window.icapPanelDoc = null; });
      opening = false;
      move(aside);
      if (window.icap_app_redraw) window.icap_app_redraw();
    };
    ready();
  };

  // What the app's told, when it changes.
  let last = '';
  window.icapNativePost = (state) => {
    if (!window.icapNative || state === last) return;
    last = state;
    window.icapNative.post(state);
  };
})();
