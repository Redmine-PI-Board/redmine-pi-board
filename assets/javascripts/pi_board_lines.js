(() => {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const STORAGE_KEY = 'piBoardDependencyLines';
  let selected = null;      // issue number of the selected card, as text
  let scheduled = false;

  function canvas() { return document.querySelector('.pi-board-canvas'); }
  function overlay() { return document.querySelector('.pi-board-lines'); }
  function board() { return document.getElementById('pi-board'); }
  function toggle() { return document.getElementById('pi-board-lines-toggle'); }
  function enabled() { const box = toggle(); return !!box && box.checked; }
  function cardElement(id) { return document.querySelector('.pi-card[data-issue-id="' + id + '"]'); }

  function remember(on) {
    try { window.localStorage.setItem(STORAGE_KEY, on ? '1' : '0'); } catch { /* private mode */ }
  }

  function recall() {
    try { return window.localStorage.getItem(STORAGE_KEY) === '1'; } catch { return false; }
  }

  // [predecessor, successor, level] of each dependency: the issue numbers and
  // "blue", "orange", "red" or null. From the board's data (PB-908), so they are
  // always those of the cards the board shows.
  function pairs() {
    const data = window.PiBoard && window.PiBoard.grid.data();
    return data ? data.dependency_pairs : [];
  }

  // Where a card is, in screen coordinates. A card scrolled out of its cell is
  // pinned to the cell's edge, so its lines point to where it is.
  function geometry(card) {
    const r = card.getBoundingClientRect();
    const cell = card.closest('.pi-cell__cards');
    if (!cell) { return { left: r.left, right: r.right, y: (r.top + r.bottom) / 2, clamped: false }; }
    const c = cell.getBoundingClientRect();
    const top = Math.max(r.top, c.top);
    const bottom = Math.min(r.bottom, c.bottom);
    if (bottom <= top) {
      return { left: r.left, right: r.right, y: r.bottom <= c.top ? c.top : c.bottom, clamped: true };
    }
    return { left: r.left, right: r.right, y: (top + bottom) / 2, clamped: top > r.top || bottom < r.bottom };
  }

  // A curve from one card to another: from the right edge to the left edge when the second is to
  // the right, the other way round if it is to the left, and around the right side if they are in the
  // same column. A dependency is drawn from the dependent task to the task it waits for (PB-609).
  function pathData(from, to, origin) {
    const y1 = from.y - origin.top;
    const y2 = to.y - origin.top;
    let x1;
    let x2;
    let c1;
    let c2;
    if (from.right <= to.left) {
      x1 = from.right - origin.left; x2 = to.left - origin.left;
      const forward = Math.max(30, (x2 - x1) / 2);
      c1 = x1 + forward; c2 = x2 - forward;
    } else if (to.right <= from.left) {
      x1 = from.left - origin.left; x2 = to.right - origin.left;
      const back = Math.max(30, (x1 - x2) / 2);
      c1 = x1 - back; c2 = x2 + back;
    } else {
      x1 = from.right - origin.left; x2 = to.right - origin.left;
      c1 = c2 = Math.max(x1, x2) + 40;
    }
    return 'M ' + x1 + ' ' + y1 + ' C ' + c1 + ' ' + y1 + ', ' + c2 + ' ' + y2 + ', ' + x2 + ' ' + y2;
  }

  // Marks the selected card and, with the lines on, the cards it is connected
  // to; makes the cards reachable by keyboard.
  function markCards() {
    const related = {};
    if (selected !== null && !cardElement(selected)) { selected = null; }
    if (selected !== null && enabled()) {
      pairs().forEach((pair) => {
        if (String(pair[0]) === selected) { related[pair[1]] = true; }
        if (String(pair[1]) === selected) { related[pair[0]] = true; }
      });
    }
    document.querySelectorAll('.pi-card').forEach((card) => {
      if (!card.hasAttribute('tabindex')) { card.setAttribute('tabindex', '0'); }
      card.classList.toggle('pi-card--line-selected', card.dataset.issueId === selected);
      card.classList.toggle('pi-card--line-related', !!related[card.dataset.issueId]);
    });
  }

  function draw() {
    scheduled = false;
    const svg = overlay();
    const root = canvas();
    if (!svg || !root) { return; }
    markCards();
    const layer = svg.querySelector('.pi-lines-layer');
    layer.textContent = '';
    if (!enabled()) { return; }

    const origin = root.getBoundingClientRect();
    svg.setAttribute('width', origin.width);
    svg.setAttribute('height', origin.height);
    pairs().forEach((pair) => {
      const focus = selected !== null && (String(pair[0]) === selected || String(pair[1]) === selected);
      if (selected !== null && !focus) { return; }
      const a = cardElement(pair[0]);
      const b = cardElement(pair[1]);
      // A card that is not drawn, in a collapsed row, has no place to draw a line to.
      if (!a || !b || a.offsetParent === null || b.offsetParent === null) { return; }
      const from = geometry(a);
      const to = geometry(b);
      const path = document.createElementNS(NS, 'path');
      // From the dependent task to its predecessor, so the arrowhead points at what it waits for.
      path.setAttribute('d', pathData(to, from, origin));
      // The level of the dependency (PB-609): blue, orange or red; without one the line stays neutral.
      const level = ['blue', 'orange', 'red'].indexOf(pair[2]) === -1 ? '' : pair[2];
      path.setAttribute('class', 'pi-line' + (level ? ' pi-line--' + level : '') + (focus ? ' pi-line--focus' : '') +
                                 (from.clamped || to.clamped ? ' pi-line--clamped' : ''));
      // The arrowhead is at the end of the line: it points at the predecessor.
      path.setAttribute('marker-end', 'url(#pi-board-arrow' +
                                      (level ? '-' + level : (focus ? '-focus' : '')) + ')');
      layer.appendChild(path);
    });
  }

  // Drawing waits for the next frame, so many scroll events cause one redraw.
  function schedule() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(draw);
  }

  function select(id) {
    selected = id;
    schedule();
  }

  document.addEventListener('click', (e) => {
    const target = e.target;
    if (!target.closest || !target.closest('.pi-board-canvas')) { return; }
    if (target.closest('a, button')) { return; }
    const card = target.closest('.pi-card');
    select(card && card.dataset.issueId !== selected ? card.dataset.issueId : null);
  });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && selected !== null) { select(null); return; }
    const card = e.target.classList && e.target.classList.contains('pi-card') ? e.target : null;
    if (card && (e.key === 'Enter' || e.key === ' ')) {
      e.preventDefault();
      select(card.dataset.issueId === selected ? null : card.dataset.issueId);
    }
  });

  document.addEventListener('pi-board:deselect', () => { if (selected !== null) { select(null); } });

  document.addEventListener('change', (e) => {
    if (e.target && e.target.id === 'pi-board-lines-toggle') {
      remember(e.target.checked);
      schedule();
    }
  });

  window.addEventListener('resize', schedule);
  // Scroll events do not bubble; the capture phase also catches the board's
  // and every cell's own scrolling.
  document.addEventListener('scroll', schedule, true);

  document.addEventListener('DOMContentLoaded', () => {
    const box = toggle();
    if (box) { box.checked = recall(); }
    const root = board();
    // A card dropped into another cell, or a refreshed grid, moves the cards.
    if (root) { new MutationObserver(schedule).observe(root, { childList: true, subtree: true }); }
    schedule();
  });
})();
