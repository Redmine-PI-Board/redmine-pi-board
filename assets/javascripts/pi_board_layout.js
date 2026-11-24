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
    var box = toggle();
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
    return cell.dataset.assigneeId === undefined ? 'team:' + team : 'lane:' + team + ':' + cell.dataset.assigneeId;
  }

  // The arrow is the button. The header holds other buttons ("Add absence"), and a button inside a button
  // is handled badly by keyboards and screen readers.
  function arrowOf(header, box) {
    var arrow = header.querySelector(':scope > .pi-lane-arrow');
    if (!arrow) {
      arrow = document.createElement('button');
      arrow.type = 'button';
      arrow.className = 'pi-lane-arrow';
      header.insertBefore(arrow, header.firstChild);
    }
    if (box && box.dataset.laneTitle) {
      arrow.title = box.dataset.laneTitle;
      arrow.setAttribute('aria-label', box.dataset.laneTitle);
    }
    return arrow;
  }

  function applyRows() {
    scheduled = false;
    const root = board();
    if (!root) { return; }
    const keys = collapsedRows();
    const box = toggle();
    root.querySelectorAll('.pi-board__team').forEach((header) => {
      const key = keyOf(header);
      const on = key !== null && keys.indexOf(key) !== -1;
      header.classList.add('pi-lane-toggle');
      header.classList.toggle('pi-lane--collapsed', on);
      var arrow = arrowOf(header, box);
      arrow.setAttribute('aria-expanded', on ? 'false' : 'true');
      arrow.textContent = on ? '▸' : '▾';
      cellsOf(header).forEach((cell) => { cell.classList.toggle('pi-lane--collapsed', on); });
    });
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
    var root = board();
    if (!root) { return; }
    var keys = [];
    if (collapse) {
      root.querySelectorAll('.pi-board__team').forEach(function (header) {
        var key = keyOf(header);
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

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const header = e.target.closest('.pi-board__team');
    if (header && !e.target.closest('a, button')) { flip(header); }
  });

  document.addEventListener('keydown', (e) => {
    if ((e.key === 'Enter' || e.key === ' ') && e.target.classList && e.target.classList.contains('pi-lane-toggle')) {
      e.preventDefault();
      flip(e.target);
    }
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

  document.addEventListener('pi-board:rendered', schedule);
})();
