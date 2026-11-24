(() => {
  'use strict';
  // PB-213: the user's choices for a dense board, kept for the next visit in this browser.
  const COMPACT_KEY = 'piBoardCompactCards';
  const ROWS_KEY = 'piBoardCollapsedRows';
  let scheduled = false;

  function board() { return document.getElementById('pi-board'); }
  function toggle() { return document.getElementById('pi-board-compact-toggle'); }

  // The rows are remembered per project: a team of the same name in another project is another row.
  function rowsKey() {
    const box = toggle();
    return ROWS_KEY + ':' + (box && box.dataset.projectId ? box.dataset.projectId : '');
  }

  function read(key) {
    try { return window.localStorage.getItem(key); } catch { return null; }
  }

  function write(key, value) {
    try { window.localStorage.setItem(key, value); } catch { /* private mode */ }
  }

  function collapsedRows() {
    try {
      const keys = JSON.parse(read(rowsKey()) || '[]');
      return Array.isArray(keys) ? keys : [];
    } catch { return []; }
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

  // The number of cards of a row, under its name. It is counted in the drawn cells, so it follows a refresh.
  function countCards(root) {
    root.querySelectorAll('.pi-board__team-count').forEach((label) => {
      const header = label.closest('.pi-board__team');
      const cards = cellsOf(header).reduce((sum, cell) => sum + cell.querySelectorAll('.pi-card').length, 0);
      label.textContent = `${label.dataset.label}: ${cards}`;
    });
  }

  // PB-216: the row names stick below the iteration header, and below the team row in the people view.
  function measure() {
    const root = board();
    if (!root) { return; }
    const head = root.querySelector('.pi-board__header');
    const group = root.querySelector('.pi-board__team-header');
    root.style.setProperty('--pi-header-height', `${head ? head.offsetHeight : 0}px`);
    root.style.setProperty('--pi-team-height', `${group ? group.offsetHeight : 0}px`);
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
    countCards(root);
    measure();
  }

  // A drawing of the grid can bring new rows, so the rows are collapsed again afterwards.
  function schedule() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(applyRows);
  }

  function applyCompact() {
    const on = read(COMPACT_KEY) === '1';
    const box = toggle();
    if (box) { box.checked = on; }
    const root = board();
    if (root) { root.classList.toggle('pi-board--compact', on); }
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
    write(rowsKey(), JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  function flip(header) {
    const key = keyOf(header);
    if (key === null) { return; }
    const keys = collapsedRows();
    const index = keys.indexOf(key);
    if (index === -1) { keys.push(key); } else { keys.splice(index, 1); }
    write(rowsKey(), JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  // Enter and Space come for free: the arrow is a real button.
  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const arrow = e.target.closest('.pi-lane-arrow');
    if (arrow) { flip(arrow.closest('.pi-board__team, .pi-board__team-header')); return; }
    if (e.target.closest('#pi-board-collapse-all')) { setAll(true); }
    if (e.target.closest('#pi-board-expand-all')) { setAll(false); }
  });

  document.addEventListener('change', (e) => {
    if (e.target && e.target.id === 'pi-board-compact-toggle') {
      write(COMPACT_KEY, e.target.checked ? '1' : '0');
      applyCompact();
      redrawLines();
    }
  });

  document.addEventListener('DOMContentLoaded', () => {
    applyCompact();
  });

  window.addEventListener('resize', measure);
  document.addEventListener('pi-board:rendered', schedule);
})();
