(() => {
  'use strict';
  // The user's choices for a dense board, kept for the next visit in this browser.
  const COMPACT_KEY = 'piBoardCompactCards';
  const ROWS_KEY = 'piBoardCollapsedRows';
  const LIMIT_KEY = 'piBoardCellLimit';
  const LIMITS = [3, 5, 10];
  const DEFAULT_LIMIT = 5;
  const LEVELS = { cards: '0', compact: '1', overview: '2' };
  const FOCUS_KEY = 'piBoardFocus';
  const COLUMNS_KEY = 'piBoardCollapsedColumns';
  const COLUMN_WIDTH = 'minmax(14rem, 1fr)'; // an open iteration; the stylesheet has the same default
  let scheduled = false;
  let boardTexts = null; // the texts of the board, taken from the last drawing

  function board() { return document.getElementById('pi-board'); }
  function toggle() { return document.getElementById('pi-board-level'); }

  // Every choice of the board is kept per project: another project has its own, and a team of the same
  // name in another project is another row. The other scripts keep their choices through the same
  // read and write (PiBoard.layout.store).
  function projectKey(key) {
    const box = toggle();
    return key + ':' + (box && box.dataset.projectId ? box.dataset.projectId : '');
  }

  // A browser may refuse the storage (blocked site data, private mode, a full quota): a choice then
  // lasts until the page is left.
  function read(key) {
    try { return window.localStorage.getItem(projectKey(key)); } catch { return null; }
  }

  function write(key, value) {
    try { window.localStorage.setItem(projectKey(key), value); } catch { /* kept until the page is left */ }
  }

  function collapsedRows() {
    try {
      const keys = JSON.parse(read(ROWS_KEY) || '[]');
      return Array.isArray(keys) ? keys : [];
    } catch { return []; }
  }

  // The iterations collapsed to a narrow strip, by id: the user's choice in this browser.
  function collapsedColumns() {
    try {
      const ids = JSON.parse(read(COLUMNS_KEY) || '[]');
      return Array.isArray(ids) ? ids.map(String) : [];
    } catch { return []; }
  }

  // A collapsed iteration keeps its place in the grid as a strip with its header button; its cells show nothing
  // and take no drops. The open iterations share the width it frees, so their cards can sit side by side.
  function applyColumns(root) {
    const ids = collapsedColumns();
    const collapsed = (node) => ids.indexOf(node.dataset.iterationId) !== -1;
    const tracks = Array.from(root.querySelectorAll(':scope > .pi-board__header')).map((header) => {
      const on = collapsed(header);
      const button = header.querySelector(':scope > .pi-col-toggle');
      if (button && boardTexts) {
        const label = (on ? boardTexts.column_expand : boardTexts.column_collapse).replace('%{name}', header.dataset.name);
        button.title = label;
        button.setAttribute('aria-label', label);
        button.setAttribute('aria-expanded', on ? 'false' : 'true');
        button.textContent = on ? '▸' : '◂';
      }
      return on ? 'var(--pi-col-collapsed)' : COLUMN_WIDTH;
    });
    root.querySelectorAll(':scope > [data-iteration-id]').forEach((node) => {
      node.classList.toggle('pi-col--collapsed', collapsed(node));
    });
    if (tracks.every((track) => track === COLUMN_WIDTH)) {
      root.style.removeProperty('--pi-board-tracks');
    } else {
      root.style.setProperty('--pi-board-tracks', tracks.join(' '));
    }
  }

  function flipColumn(id) {
    const ids = collapsedColumns();
    const index = ids.indexOf(id);
    if (index === -1) { ids.push(id); } else { ids.splice(index, 1); }
    write(COLUMNS_KEY, JSON.stringify(ids));
    applyRows();
    redrawLines();
  }

  // A row of the grid is its header followed by one cell per iteration.
  function cellsOf(header) {
    const count = board().querySelectorAll('.pi-board__header').length;
    const cells = [];
    let node = header.nextElementSibling;
    while (node && cells.length < count) { cells.push(node); node = node.nextElementSibling; }
    return cells;
  }

  // A row is known by the team and the person of its cells, so it stays collapsed after a refresh.
  function keyOf(header) {
    const cell = header.nextElementSibling;
    if (!cell) { return null; }
    const team = cell.dataset.teamId || '';
    if (header.classList.contains('pi-board__team-header')) { return 'group:' + team; }
    return cell.dataset.assigneeId === undefined ? 'team:' + team : 'lane:' + team + ':' + cell.dataset.assigneeId;
  }

  // The arrow is the button. The header holds other buttons ("Add absence"), and a button inside a button
  // is handled badly by keyboards and screen readers.
  function arrowOf(header, box) {
    const host = header.querySelector(':scope > .pi-board__team-name') || header;
    let arrow = host.querySelector(':scope > .pi-lane-arrow');
    if (!arrow) {
      arrow = document.createElement('button');
      arrow.type = 'button';
      arrow.className = 'pi-lane-arrow';
      host.insertBefore(arrow, host.firstChild);
    }
    if (box && box.dataset.laneTitle) {
      arrow.title = box.dataset.laneTitle;
      arrow.setAttribute('aria-label', box.dataset.laneTitle);
    }
    return arrow;
  }

  // The number of cards of a row, under its name, and of a team in the people view with its people
  // ("10 people · 900 cards"). Counted in the drawn cells, so it follows a refresh.
  function countCards(root) {
    if (!boardTexts) { return; }
    const cardsIn = (cells) => cells.reduce((sum, cell) => sum + cell.querySelectorAll('.pi-card').length, 0);
    root.querySelectorAll('.pi-board__team .pi-board__team-count').forEach((label) => {
      label.textContent = counted(boardTexts.cell_cards, cardsIn(cellsOf(label.closest('.pi-board__team'))));
    });
    root.querySelectorAll('.pi-board__team-header').forEach((group) => {
      const label = group.querySelector('.pi-board__team-count');
      if (!label) { return; }
      const lanes = lanesOf(group);
      label.textContent = `${counted(boardTexts.people_count, lanes.length)} · ` +
        counted(boardTexts.cell_cards, cardsIn(lanes.flatMap((lane) => lane.cells)));
    });
  }

  // Focus mode hides the header and the menu of Redmine; the board then gets the freed height.
  function applyFocus() {
    const on = read(FOCUS_KEY) === '1';
    document.body.classList.toggle('pi-board-focus', on);
    const button = document.getElementById('pi-board-focus');
    if (button) { button.setAttribute('aria-pressed', on ? 'true' : 'false'); }
    measure();
    redrawLines();
  }

  // 3, 5 or 10 cards per cell, or all of them.
  function cellLimit() {
    const stored = read(LIMIT_KEY);
    if (stored === 'all') { return Infinity; }
    const value = Number.parseInt(stored, 10);
    return LIMITS.indexOf(value) === -1 ? DEFAULT_LIMIT : value;
  }

  function applyLimitChoice() {
    const select = document.getElementById('pi-board-cell-limit');
    if (select) { select.value = cellLimit() === Infinity ? 'all' : String(cellLimit()); }
  }

  // A text of the board with a number: { one, other } from the server, %{count} replaced.
  function counted(text, count) {
    return (count === 1 ? text.one : text.other).replace('%{count}', String(count));
  }

  function moreText(hidden) {
    const parts = [counted(boardTexts.cell_more, hidden.count)];
    if (hidden.match > 0) { parts.push(counted(boardTexts.cell_match, hidden.match)); }
    if (hidden.warnings > 0) { parts.push(counted(boardTexts.cell_warnings, hidden.warnings)); }
    return parts.join(' · ');
  }

  // A cell never scrolls. It shows its first cards, the user chooses how many, and a link says what is
  // hidden. The link sits behind the cards, not in them: the grid keeps the cards of a cell in place.
  function limitCell(cell, key, open, limit) {
    const box = cell.querySelector(':scope > .pi-cell__cards');
    if (!box) { return; }
    const cards = Array.from(box.children).filter((node) => node.classList.contains('pi-card'));
    const hidden = { count: 0, match: 0, warnings: 0 };
    cards.forEach((card, index) => {
      const beyond = !open && index >= limit;
      card.classList.toggle('pi-card--beyond', beyond);
      if (!beyond) { return; }
      hidden.count += 1;
      if (card.dataset.match === 'true') { hidden.match += 1; }
      if (card.classList.contains('pi-card--warning')) { hidden.warnings += 1; }
    });
    let link = cell.querySelector(':scope > .pi-cell__more');
    if (cards.length <= limit) {
      if (link) { link.remove(); }
      return;
    }
    if (!link) {
      link = document.createElement('button');
      link.type = 'button';
      link.className = 'pi-cell__more';
      box.after(link);
    }
    link.dataset.rowKey = key;
    link.title = boardTexts.cell_show_all;
    link.textContent = open ? boardTexts.cell_show_fewer : moreText(hidden);
  }

  // "show all" under the name of a row that has more cards in a cell than the cap, "show fewer" while
  // it is open; none where every cell shows all its cards.
  function rowLink(header, key, open, needed) {
    const name = header.querySelector(':scope > .pi-board__team-name') || header;
    let link = name.querySelector(':scope > .pi-row__all');
    if (!needed) { if (link) { link.remove(); } return; }
    if (!link) {
      link = document.createElement('button');
      link.type = 'button';
      link.className = 'pi-row__all';
      name.appendChild(link);
    }
    link.dataset.rowKey = key;
    link.textContent = open ? boardTexts.cell_show_fewer : boardTexts.row_show_all;
    link.setAttribute('aria-expanded', open ? 'true' : 'false');
  }

  // At the overview level a cell shows all its squares; a row opened as cards ("cards:<row>") keeps the limit.
  function limitCells(root, keys) {
    if (!boardTexts) { return; }
    const overview = root.classList.contains('pi-board--overview');
    root.querySelectorAll('.pi-board__team').forEach((header) => {
      const key = keyOf(header);
      const open = key !== null && keys.indexOf(`all:${key}`) !== -1;
      const asCards = key !== null && keys.indexOf(`cards:${key}`) !== -1;
      const limit = overview && !asCards ? Infinity : cellLimit();
      let needed = false;
      cellsOf(header).forEach((cell) => {
        cell.classList.toggle('pi-row--cards', asCards);
        limitCell(cell, key, open, limit);
        needed = needed || cell.querySelectorAll(':scope > .pi-cell__cards > .pi-card').length > limit;
      });
      rowLink(header, key, open, key !== null && needed);
    });
  }

  // What the first line of a cell adds to its load, at every level: "12 cards · ⚠ 3".
  function summarizeCells(root) {
    if (!boardTexts) { return; }
    root.querySelectorAll('.pi-cell').forEach((cell) => {
      const load = cell.querySelector(':scope > .pi-cell__load');
      if (!load) { return; }
      const cards = counted(boardTexts.cell_cards, cell.querySelectorAll('.pi-card').length);
      const warnings = cell.querySelectorAll('.pi-card--warning').length;
      load.dataset.summary = warnings > 0 ? `${cards} · ⚠ ${warnings}` : cards;
    });
  }

  // The key of the row of a cell, the same as the key of its header.
  function keyOfCell(cell) {
    const team = cell.dataset.teamId || '';
    return cell.dataset.assigneeId === undefined ? `team:${team}` : `lane:${team}:${cell.dataset.assigneeId}`;
  }

  function toggleEntry(entry) {
    const keys = collapsedRows();
    const index = keys.indexOf(entry);
    if (index === -1) { keys.push(entry); } else { keys.splice(index, 1); }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  // "Show all" opens one row. It is remembered like a collapsed row, under its own key.
  function showAll(key) {
    const keys = collapsedRows();
    const entry = `all:${key}`;
    const index = keys.indexOf(entry);
    if (index === -1) { keys.push(entry); } else { keys.splice(index, 1); }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  // The row names stick below the iteration header, and below the team row in the people view.
  function measure() {
    const root = board();
    if (!root) { return; }
    const head = root.querySelector('.pi-board__header');
    const group = root.querySelector('.pi-board__team-header');
    root.style.setProperty('--pi-header-height', `${head ? head.offsetHeight : 0}px`);
    root.style.setProperty('--pi-team-height', `${group ? group.offsetHeight : 0}px`);
    // The board gets the rest of the window from its own top edge, so the page does not scroll as well.
    const top = root.getBoundingClientRect().top + window.scrollY;
    root.style.setProperty('--pi-board-max-height', `${Math.max(window.innerHeight - top - 16, 320)}px`);
  }

  // The rows of the people below the header of a team: each one is a header followed by one cell per iteration.
  function lanesOf(group) {
    const count = board().querySelectorAll('.pi-board__header').length;
    const lanes = [];
    let node = group;
    for (let i = 0; i <= count && node; i += 1) { node = node.nextElementSibling; }
    while (node && node.classList.contains('pi-board__lane')) {
      lanes.push({ header: node, cells: cellsOf(node) });
      for (let i = 0; i <= count && node; i += 1) { node = node.nextElementSibling; }
    }
    return lanes;
  }

  function applyRows() {
    scheduled = false;
    const root = board();
    if (!root) { return; }
    const keys = collapsedRows();
    const box = toggle();
    const mark = (header, on) => {
      header.classList.toggle('pi-lane--collapsed', on);
      const arrow = arrowOf(header, box);
      arrow.setAttribute('aria-expanded', on ? 'false' : 'true');
      arrow.textContent = on ? '▸' : '▾';
    };
    // A collapsed team hides the rows of its people.
    root.querySelectorAll('.pi-board__team-header').forEach((group) => {
      const on = keys.indexOf(keyOf(group)) !== -1;
      mark(group, on);
      lanesOf(group).forEach((lane) => {
        [lane.header, ...lane.cells].forEach((node) => { node.classList.toggle('pi-lane--hidden', on); });
      });
    });
    root.querySelectorAll('.pi-board__team').forEach((header) => {
      const key = keyOf(header);
      const on = key !== null && keys.indexOf(key) !== -1;
      mark(header, on);
      cellsOf(header).forEach((cell) => { cell.classList.toggle('pi-lane--collapsed', on); });
    });
    applyColumns(root);
    limitCells(root, keys);
    summarizeCells(root);
    countCards(root);
    measure();
  }

  // A drawing of the grid can bring new rows, so the rows are collapsed again afterwards.
  function schedule() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(applyRows);
  }

  // The level of detail: 0 cards, 1 compact (as before), 2 overview.
  function applyCompact() {
    const level = read(COMPACT_KEY);
    const box = toggle();
    if (box) { box.value = level === LEVELS.overview ? 'overview' : (level === LEVELS.compact ? 'compact' : 'cards'); }
    const root = board();
    if (root) {
      root.classList.toggle('pi-board--compact', level === LEVELS.compact);
      root.classList.toggle('pi-board--overview', level === LEVELS.overview);
    }
    // The overview shows every card of a cell, so the cap does not apply there.
    const cap = document.getElementById('pi-board-cell-limit');
    if (cap) { cap.disabled = level === LEVELS.overview; }
  }

  // The dependency lines follow the cards: they redraw on a resize.
  function redrawLines() { window.dispatchEvent(new Event('resize')); }

  // "Collapse all" and "Expand all" act on every row of this project.
  function setAll(collapse) {
    const root = board();
    if (!root) { return; }
    const keys = [];
    if (collapse) {
      root.querySelectorAll('.pi-board__team, .pi-board__team-header').forEach((header) => {
        const key = keyOf(header);
        if (key !== null && keys.indexOf(key) === -1) { keys.push(key); }
      });
    }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  function flip(header) {
    const key = keyOf(header);
    if (key === null) { return; }
    const keys = collapsedRows();
    const index = keys.indexOf(key);
    if (index === -1) { keys.push(key); } else { keys.splice(index, 1); }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  // Enter and Space come for free: the arrow is a real button.
  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    if (e.target.closest('#pi-board-focus')) {
      write(FOCUS_KEY, read(FOCUS_KEY) === '1' ? '0' : '1');
      applyFocus();
      return;
    }
    // At the overview level a click on a cell opens its row as cards; a click on its header closes it again.
    const column = e.target.closest('.pi-col-toggle');
    if (column) { flipColumn(column.closest('.pi-board__header').dataset.iterationId); return; }
    const overviewCell = e.target.closest('.pi-board--overview .pi-cell:not(.pi-col--collapsed)');
    if (overviewCell && !e.target.closest('.pi-card, a, button, input, select, textarea')) {
      const asCards = overviewCell.classList.contains('pi-row--cards');
      // The first line of a closed cell selects it for the dependency lines (pi_board_lines.js).
      if (asCards ? e.target.closest('.pi-cell__load') : !e.target.closest('.pi-cell__load')) {
        toggleEntry(`cards:${keyOfCell(overviewCell)}`);
        return;
      }
    }
    const more = e.target.closest('.pi-cell__more, .pi-row__all');
    if (more) { showAll(more.dataset.rowKey); return; }
    const arrow = e.target.closest('.pi-lane-arrow');
    if (arrow) { flip(arrow.closest('.pi-board__team, .pi-board__team-header')); return; }
    if (e.target.closest('#pi-board-collapse-all')) { setAll(true); }
    if (e.target.closest('#pi-board-expand-all')) { setAll(false); }
  });

  document.addEventListener('change', (e) => {
    if (e.target && e.target.id === 'pi-board-level') {
      write(COMPACT_KEY, LEVELS[e.target.value] || LEVELS.cards);
      applyCompact();
      applyRows();
      redrawLines();
    }
  });

  document.addEventListener('change', (e) => {
    if (e.target && e.target.id === 'pi-board-cell-limit') {
      write(LIMIT_KEY, e.target.value);
      applyRows();
      redrawLines();
    }
  });

  document.addEventListener('DOMContentLoaded', () => {
    applyCompact();
    applyLimitChoice();
    applyFocus();
  });

  // Opens what hides a card: its collapsed iteration, row and team, and the "+ n more" of its cell.
  function reveal(card) {
    const cell = card.closest('.pi-cell');
    if (!cell) { return; }
    write(COLUMNS_KEY, JSON.stringify(collapsedColumns().filter((id) => id !== cell.dataset.iterationId)));
    const key = keyOfCell(cell);
    const group = `group:${cell.dataset.teamId || ''}`;
    const keys = collapsedRows().filter((entry) => entry !== key && entry !== group);
    const all = `all:${key}`;
    if (card.classList.contains('pi-card--beyond') && keys.indexOf(all) === -1) { keys.push(all); }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
  }

  window.PiBoard = Object.assign(window.PiBoard || {}, { layout: { reveal, refresh: applyRows, store: { read, write } } });

  window.addEventListener('resize', measure);
  // The board's top edge moves when the toolbar wraps, a message shows or hides, or focus mode changes the
  // page: the board is fitted to the window again, so the page itself does not scroll.
  document.addEventListener('DOMContentLoaded', () => {
    if (!window.ResizeObserver) { return; }
    const watch = new ResizeObserver(measure);
    document.querySelectorAll('.pi-board-toolbar, .pi-board-message').forEach((node) => watch.observe(node));
  });
  document.addEventListener('pi-board:rendered', (e) => {
    if (e.detail && e.detail.data) { boardTexts = e.detail.data.texts; }
    schedule();
  });
})();
