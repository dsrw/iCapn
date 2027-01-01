// Drag to reorder: the DOM half. main/drag.nim decides when a drag starts and what
// a drop does; this draws it. A copy of the item follows the pointer, the item
// itself dims, and a line shows where it will land among the items that share
// its parent and its data-drag (and data-list, for steps). Swapping (the knob
// layout's switches, data-drag="kl", anywhere in their .kl): the one it would
// swap with is lit instead, and the result is that one's data-id.
window.icapDrag = (() => {
  let s = null;

  function siblings(el) {
    if (el.dataset.drag === 'kl') return [...el.closest('.kl').querySelectorAll('[data-drag="kl"]')];
    const sel = `:scope > [data-drag="${el.dataset.drag}"]` +
      (el.dataset.list ? `[data-list="${el.dataset.list}"]` : '');
    return [...el.parentNode.querySelectorAll(sel)];
  }

  function begin(el, x, y) {
    const all = siblings(el);
    const doc = el.ownerDocument;          // (the app's panel is a document of its own)
    const r = el.getBoundingClientRect();
    const ghost = el.cloneNode(true);
    ghost.classList.add('drag-ghost');
    Object.assign(ghost.style, {
      position: 'fixed', left: `${r.left}px`, top: `${r.top}px`,
      width: `${r.width}px`, height: `${r.height}px`, margin: '0',
      pointerEvents: 'none', zIndex: '1000',
    });
    doc.body.appendChild(ghost);
    const line = doc.createElement('div');
    line.className = 'drop-line';
    doc.body.appendChild(line);
    el.classList.add('drag-from');
    doc.documentElement.classList.add('dragging');
    s = {
      el, doc, ghost, line, from: all.indexOf(el), to: all.indexOf(el),
      others: all.filter((e) => e !== el), dx: x - r.left, dy: y - r.top,
      vertical: el.dataset.drag === 'step', swap: el.dataset.drag === 'kl', over: null,
    };
    return move(x, y);
  }

  function move(x, y) {
    // Where it would land: how many of the others come before the pointer,
    // in reading order (rows of chips wrap).
    if (!s) return -1;
    s.ghost.style.left = `${x - s.dx}px`;
    s.ghost.style.top = `${y - s.dy}px`;
    if (s.swap) {
      const over = s.others.find((e) => {
        const r = e.getBoundingClientRect();
        return x >= r.left && x <= r.right && y >= r.top && y <= r.bottom;
      }) || null;
      if (over !== s.over) {
        if (s.over) s.over.classList.remove('drop-to');
        if (over) over.classList.add('drop-to');
        s.over = over;
      }
      s.to = over ? Number(over.dataset.id) : -1;
      return s.to;
    }
    const rs = s.others.map((e) => e.getBoundingClientRect());
    let to = 0;
    for (const r of rs) {
      const before = s.vertical ? y > r.top + r.height / 2
        : y > r.bottom || (y >= r.top && x > r.left + r.width / 2);
      if (before) to++;
    }
    s.to = to;
    const line = s.line.style;
    if (rs.length === 0 || to === s.from) { line.display = 'none'; return to; }
    line.display = 'block';
    const last = to >= rs.length;
    const r = last ? rs[rs.length - 1] : rs[to];
    if (s.vertical) {
      const at = last ? r.bottom + 3 : r.top - 4;
      Object.assign(line, { left: `${r.left}px`, top: `${at - 1}px`, width: `${r.width}px`, height: '3px' });
    } else {
      const at = last ? r.right + 4 : r.left - 5;
      Object.assign(line, { left: `${at - 1}px`, top: `${r.top}px`, width: '3px', height: `${r.height}px` });
    }
    return to;
  }

  function end() {
    // Where it landed (its place once it's out of the list), or -1.
    if (!s) return -1;
    const to = s.to;
    s.ghost.remove();
    s.line.remove();
    if (s.over) s.over.classList.remove('drop-to');
    s.el.classList.remove('drag-from');
    s.doc.documentElement.classList.remove('dragging');
    s = null;
    return to;
  }

  return { begin, move, end };
})();
