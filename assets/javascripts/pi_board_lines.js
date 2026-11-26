(() => {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const STORAGE_KEY = 'piBoardLinesMode';
  const MODES = ['off', 'selected', 'problems', 'all'];
  const DEFAULT_MODE = 'selected';
  let selected = null;      // issue number of the selected card, as text
  let scheduled = false;

  function canvas() { return document.querySelector('.pi-board-canvas'); }
  function overlay() { return document.querySelector('.pi-board-lines'); }
  function board() { return document.getElementById('pi-board'); }
  function modeBox() { return document.getElementById('pi-board-lines-mode'); }
  function mode() { const box = modeBox(); return box ? box.value : DEFAULT_MODE; }
  function cardElement(id) { return document.querySelector('.pi-card[data-issue-id="' + id + '"]'); }

  // Kept per project, like the board's other choices (pi_board_layout.js).
  function scoped(key) { return window.PiBoard && window.PiBoard.layout ? window.PiBoard.layout.projectKey(key) : key; }

  function remember(value) {
    try { window.localStorage.setItem(scoped(STORAGE_KEY), value); } catch { /* private mode */ }
  }

  // The mode of the lines (PB-610); "selected card" until the user chooses another.
  function recall() {
    try {
      const value = window.localStorage.getItem(scoped(STORAGE_KEY));
      return MODES.indexOf(value) === -1 ? DEFAULT_MODE : value;
    } catch { return DEFAULT_MODE; }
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

  // Where a line of a card ends: the card, or for a card behind "+ n more" (PB-217) that link of its cell
  // (PB-610); null for a card that is not drawn at all, in a collapsed row or team.
  function anchor(card) {
    if (!card) { return null; }
    if (card.offsetParent !== null) { return card; }
    const cell = card.classList.contains('pi-card--beyond') ? card.closest('.pi-cell') : null;
    const more = cell ? cell.querySelector(':scope > .pi-cell__more') : null;
    return more && more.offsetParent !== null ? more : null;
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
    if (selected !== null && mode() !== 'off') {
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

  // The overview (PB-610): one string for all the dependencies between two cells, with their count; red where
  // the order is wrong, orange where a task waits within its own iteration.
  function drawStrings(layer, origin, problemsOnly) {
    const strings = new Map();
    pairs().forEach((pair) => {
      const level = pair[2];
      if (problemsOnly && level !== 'red' && level !== 'orange') { return; }
      const a = cardElement(pair[0]);
      const b = cardElement(pair[1]);
      if (!a || !b || a.offsetParent === null || b.offsetParent === null) { return; }
      const predecessor = a.closest('.pi-cell');
      const dependent = b.closest('.pi-cell');
      if (!predecessor || !dependent || predecessor === dependent) { return; }
      const targets = strings.get(predecessor) || new Map();
      const known = targets.get(dependent) || { count: 0, level: '' };
      known.count += 1;
      if (level === 'red' || (level === 'orange' && known.level !== 'red')) { known.level = level; }
      targets.set(dependent, known);
      strings.set(predecessor, targets);
    });
    strings.forEach((targets, predecessor) => {
      targets.forEach((known, dependent) => {
        const from = geometry(dependent);
        const to = geometry(predecessor);
        const suffix = known.level ? '-' + known.level : '';
        const path = document.createElementNS(NS, 'path');
        path.setAttribute('d', pathData(from, to, origin));
        path.setAttribute('class', 'pi-line pi-line--string' + (known.level ? ' pi-line--' + known.level : ''));
        path.setAttribute('style', 'stroke-width: ' + Math.min(8, 1.5 + Math.log2(known.count) * 1.5) + 'px');
        path.setAttribute('marker-end', 'url(#pi-board-arrow' + suffix + ')');
        layer.appendChild(path);
        const label = document.createElementNS(NS, 'text');
        label.setAttribute('class', 'pi-line__count' + (known.level ? ' pi-line__count--' + known.level : ''));
        label.setAttribute('x', ((from.left + from.right) / 2 + (to.left + to.right) / 2) / 2 - origin.left);
        label.setAttribute('y', (from.y + to.y) / 2 - origin.top);
        label.textContent = String(known.count);
        layer.appendChild(label);
      });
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
    const current = mode();
    if (current === 'off' || (current === 'selected' && selected === null)) { return; }

    const origin = root.getBoundingClientRect();
    svg.setAttribute('width', origin.width);
    svg.setAttribute('height', origin.height);
    const overview = board() && board().classList.contains('pi-board--overview');
    if (overview && selected === null && (current === 'all' || current === 'problems')) {
      drawStrings(layer, origin, current === 'problems');
      return;
    }
    pairs().forEach((pair) => {
      const focus = selected !== null && (String(pair[0]) === selected || String(pair[1]) === selected);
      if (current === 'problems' && pair[2] !== 'red' && pair[2] !== 'orange') { return; }
      if (current !== 'problems' && selected !== null && !focus) { return; }
      const a = anchor(cardElement(pair[0]));
      const b = anchor(cardElement(pair[1]));
      // A card that is not drawn, in a collapsed row, has no place to draw a line to.
      if (!a || !b) { return; }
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
    if (e.target && e.target.id === 'pi-board-lines-mode') {
      remember(e.target.value);
      schedule();
    }
  });

  window.addEventListener('resize', schedule);
  // Scroll events do not bubble; the capture phase also catches the board's
  // and every cell's own scrolling.
  document.addEventListener('scroll', schedule, true);

  document.addEventListener('DOMContentLoaded', () => {
    const box = modeBox();
    if (box) { box.value = recall(); }
    const root = board();
    // A card dropped into another cell, or a refreshed grid, moves the cards.
    if (root) { new MutationObserver(schedule).observe(root, { childList: true, subtree: true }); }
    schedule();
  });
})();
