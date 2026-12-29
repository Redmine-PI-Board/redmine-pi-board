(() => {
  'use strict';
  const NS = 'http://www.w3.org/2000/svg';
  const STORAGE_KEY = 'piBoardLinesMode';
  const MODES = ['off', 'selected', 'all'];
  const DEFAULT_MODE = 'selected';
  let selected = null;      // issue number of the selected card, as text
  let selectedCell = null;  // in the overview: the key of the selected cell
  let scheduled = false;

  function canvas() { return document.querySelector('.pi-board-canvas'); }
  function overlay() { return document.querySelector('.pi-board-lines'); }
  function board() { return document.getElementById('pi-board'); }
  function modeBox() { return document.getElementById('pi-board-lines-mode'); }
  function mode() { const box = modeBox(); return box ? box.value : DEFAULT_MODE; }
  function cardElement(id) { return document.querySelector('.pi-card[data-issue-id="' + id + '"]'); }
  // A cell is found again by its team, person and iteration after the board was drawn anew.
  function cellKey(cell) { return [cell.dataset.teamId, cell.dataset.assigneeId || '', cell.dataset.iterationId].join('|'); }
  function cellElement(key) {
    return [...document.querySelectorAll('#pi-board .pi-cell')].find((cell) => cellKey(cell) === key) || null;
  }

  // The mode of the lines, kept per project like the board's other choices (pi_board_layout.js);
  // "selected card" until the user chooses another.
  function recall() {
    const value = window.PiBoard.layout.store.read(STORAGE_KEY);
    return MODES.indexOf(value) === -1 ? DEFAULT_MODE : value;
  }

  // [predecessor, successor, level] of each dependency: the issue numbers and
  // "blue", "orange", "red" or null. From the board's data; a card
  // that a filter hides has no element, and so no line.
  function pairs() {
    const data = window.PiBoard && window.PiBoard.grid.data();
    return data ? data.dependency_pairs : [];
  }

  // Where a card is, in screen coordinates. A card outside the box of its cell's cards is pinned to
  // the box's edge: the browser skips drawing the cards of a box out of view (content-visibility in
  // pi_board.css) and gives the box a placeholder height, so its cards can lie beyond it.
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

  // Where a line of a card ends: the card, or for a card behind "+ n more" that link of its cell;
  // null for a card that is not drawn at all, in a collapsed row or team.
  function anchor(card) {
    if (!card) { return null; }
    if (card.offsetParent !== null) { return card; }
    const cell = card.classList.contains('pi-card--beyond') ? card.closest('.pi-cell') : null;
    const more = cell ? cell.querySelector(':scope > .pi-cell__more') : null;
    return more && more.offsetParent !== null ? more : null;
  }

  // A curve from one card to another: from the right edge to the left edge when the second is to
  // the right, the other way round if it is to the left, and around the right side if they are in the
  // same column (around the left side in the last column). A dependency is drawn from the dependent
  // task to the task it waits for.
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
    } else if (Math.max(from.right, to.right) - origin.left + 40 <= origin.width) {
      x1 = from.right - origin.left; x2 = to.right - origin.left;
      c1 = c2 = Math.max(x1, x2) + 40;
    } else {
      // The last column has no room on its right: the board would cut the curve and its arrow.
      x1 = from.left - origin.left; x2 = to.left - origin.left;
      c1 = c2 = Math.min(x1, x2) - 40;
    }
    return 'M ' + x1 + ' ' + y1 + ' C ' + c1 + ' ' + y1 + ', ' + c2 + ' ' + y2 + ', ' + x2 + ' ' + y2;
  }

  // Marks the selected card and, with the lines on, the cards it is connected to. Runs on every
  // scroll frame, so it touches only the marked cards, not every card of the board.
  function markCards() {
    document.querySelectorAll('.pi-card--line-selected, .pi-card--line-related').forEach((card) => {
      card.classList.remove('pi-card--line-selected', 'pi-card--line-related');
    });
    const card = selected === null ? null : cardElement(selected);
    if (!card) { selected = null; return; }
    card.classList.add('pi-card--line-selected');
    if (mode() === 'off') { return; }
    pairs().forEach((pair) => {
      const other = String(pair[0]) === selected ? pair[1] : (String(pair[1]) === selected ? pair[0] : null);
      if (other !== null) { cardElement(other)?.classList.add('pi-card--line-related'); }
    });
  }

  // The overview: one string for all the dependencies between two cells, with their count; red where
  // the order is wrong, orange where a task waits within its own iteration. Only the strings of one cell when
  // a cell is selected.
  function drawStrings(layer, origin, only) {
    const strings = new Map();
    pairs().forEach((pair) => {
      const level = pair[2];
      const a = cardElement(pair[0]);
      const b = cardElement(pair[1]);
      if (!a || !b || a.offsetParent === null || b.offsetParent === null) { return; }
      const predecessor = a.closest('.pi-cell');
      const dependent = b.closest('.pi-cell');
      if (!predecessor || !dependent || predecessor === dependent) { return; }
      if (only && predecessor !== only && dependent !== only) { return; }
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

  // "+ n more" names how many of the drawn lines end at it while a card is selected.
  function markLinked(counts) {
    document.querySelectorAll('.pi-cell__more[data-linked]').forEach((more) => { delete more.dataset.linked; });
    const data = window.PiBoard && window.PiBoard.grid.data();
    const text = data && data.texts.lines_linked;
    if (!text) { return; }
    counts.forEach((count, more) => {
      more.dataset.linked = window.PiBoard.render.counted(text, count);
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
    const linked = new Map();
    const current = mode();
    const overview = board() && board().classList.contains('pi-board--overview');
    const cell = overview && selectedCell !== null ? cellElement(selectedCell) : null;
    document.querySelectorAll('.pi-cell--line-selected').forEach((other) => { if (other !== cell) { other.classList.remove('pi-cell--line-selected'); } });
    if (cell) { cell.classList.toggle('pi-cell--line-selected', current !== 'off'); }
    if (current === 'off' || (current === 'selected' && selected === null && !cell)) { markLinked(linked); return; }

    const origin = root.getBoundingClientRect();
    svg.setAttribute('width', origin.width);
    svg.setAttribute('height', origin.height);
    if (overview && selected === null) {
      drawStrings(layer, origin, cell);
      markLinked(linked);
      return;
    }
    pairs().forEach((pair) => {
      const focus = selected !== null && (String(pair[0]) === selected || String(pair[1]) === selected);
      if (selected !== null && !focus) { return; }
      const a = anchor(cardElement(pair[0]));
      const b = anchor(cardElement(pair[1]));
      // A card that is not drawn, in a collapsed row, has no place to draw a line to.
      if (!a || !b) { return; }
      [a, b].forEach((end) => {
        if (focus && end.classList.contains('pi-cell__more')) { linked.set(end, (linked.get(end) || 0) + 1); }
      });
      const from = geometry(a);
      const to = geometry(b);
      const path = document.createElementNS(NS, 'path');
      // From the dependent task to its predecessor, so the arrowhead points at what it waits for.
      path.setAttribute('d', pathData(to, from, origin));
      // The level of the dependency: blue, orange or red; without one the line stays neutral.
      const level = ['blue', 'orange', 'red'].indexOf(pair[2]) === -1 ? '' : pair[2];
      path.setAttribute('class', 'pi-line' + (level ? ' pi-line--' + level : '') + (focus ? ' pi-line--focus' : '') +
                                 (from.clamped || to.clamped ? ' pi-line--clamped' : ''));
      // The arrowhead is at the end of the line: it points at the predecessor.
      path.setAttribute('marker-end', 'url(#pi-board-arrow' +
                                      (level ? '-' + level : (focus ? '-focus' : '')) + ')');
      layer.appendChild(path);
    });
    markLinked(linked);
  }

  // Drawing waits for the next frame, so many scroll events cause one redraw.
  function schedule() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(draw);
  }

  // The browser lays out the cells it skipped (content-visibility in pi_board.css) only after a drawing, and
  // every card below moves without a scroll or a change of the grid: the lines follow the sizes too. Starting
  // over lets go of the cells a refresh replaced.
  const sizes = new ResizeObserver(schedule);
  function watchSizes(root) {
    sizes.disconnect();
    root.querySelectorAll(':scope > *, .pi-cell__cards').forEach((node) => sizes.observe(node));
  }

  function select(id) {
    selected = id;
    selectedCell = null;
    schedule();
  }

  document.addEventListener('click', (e) => {
    const target = e.target;
    if (!target.closest || !target.closest('.pi-board-canvas')) { return; }
    if (target.closest('a, button')) { return; }
    // In the overview, a click on the first line of a cell selects the cell for its strings.
    const load = target.closest('.pi-board--overview .pi-cell:not(.pi-row--cards) > .pi-cell__load');
    if (load && mode() !== 'off') {
      const key = cellKey(load.closest('.pi-cell'));
      selected = null;
      selectedCell = key === selectedCell ? null : key;
      schedule();
      return;
    }
    const card = target.closest('.pi-card');
    select(card && card.dataset.issueId !== selected ? card.dataset.issueId : null);
  });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && (selected !== null || selectedCell !== null)) { select(null); return; }
    const card = e.target.classList && e.target.classList.contains('pi-card') ? e.target : null;
    if (card && (e.key === 'Enter' || e.key === ' ')) {
      e.preventDefault();
      select(card.dataset.issueId === selected ? null : card.dataset.issueId);
    }
  });

  document.addEventListener('pi-board:deselect', () => { if (selected !== null || selectedCell !== null) { select(null); } });

  document.addEventListener('change', (e) => {
    if (e.target && e.target.id === 'pi-board-lines-mode') {
      window.PiBoard.layout.store.write(STORAGE_KEY, e.target.value);
      schedule();
    }
  });

  // The layout asks for the lines again when it moves the cards without changing the grid (pi_board_layout.js).
  window.PiBoard = Object.assign(window.PiBoard || {}, { lines: { redraw: schedule } });

  window.addEventListener('resize', schedule);
  // Scroll events do not bubble; the capture phase also catches the board's
  // and every cell's own scrolling.
  document.addEventListener('scroll', schedule, true);

  document.addEventListener('DOMContentLoaded', () => {
    const box = modeBox();
    if (box) { box.value = recall(); }
    const root = board();
    if (root) {
      watchSizes(root);
      // A card dropped into another cell, or a refreshed grid, moves the cards and may bring new cells.
      new MutationObserver(() => { watchSizes(root); schedule(); }).observe(root, { childList: true, subtree: true });
    }
    schedule();
  });
})();
