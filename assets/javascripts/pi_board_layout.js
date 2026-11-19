(function () {
  'use strict';
  // PB-213: the user's choices for a dense board, kept for the next visit in this browser.
  var COMPACT_KEY = 'piBoardCompactCards';
  var ROWS_KEY = 'piBoardCollapsedRows';
  var scheduled = false;

  function board() { return document.getElementById('pi-board'); }
  function toggle() { return document.getElementById('pi-board-compact-toggle'); }

  function read(key) {
    try { return window.localStorage.getItem(key); } catch (e) { return null; }
  }

  function write(key, value) {
    try { window.localStorage.setItem(key, value); } catch (e) { /* private mode */ }
  }

  function collapsedRows() {
    try {
      var keys = JSON.parse(read(ROWS_KEY) || '[]');
      return Array.isArray(keys) ? keys : [];
    } catch (e) { return []; }
  }

  // A row of the grid is its header followed by one cell per iteration.
  function cellsOf(header) {
    var count = board().querySelectorAll('.pi-board__header').length;
    var cells = [];
    var node = header.nextElementSibling;
    while (node && cells.length < count) { cells.push(node); node = node.nextElementSibling; }
    return cells;
  }

  // A row is known by the team and the person of its cells, so it stays collapsed after a refresh.
  function keyOf(header) {
    var cell = header.nextElementSibling;
    if (!cell) { return null; }
    var team = cell.dataset.teamId || '';
    return cell.dataset.assigneeId === undefined ? 'team:' + team : 'lane:' + team + ':' + cell.dataset.assigneeId;
  }

  function applyRows() {
    scheduled = false;
    var root = board();
    if (!root) { return; }
    var keys = collapsedRows();
    var box = toggle();
    root.querySelectorAll('.pi-board__team').forEach(function (header) {
      var key = keyOf(header);
      var on = key !== null && keys.indexOf(key) !== -1;
      header.classList.add('pi-lane-toggle');
      header.classList.toggle('pi-lane--collapsed', on);
      header.setAttribute('role', 'button');
      header.setAttribute('tabindex', '0');
      header.setAttribute('aria-expanded', on ? 'false' : 'true');
      if (box && box.dataset.laneTitle) { header.title = box.dataset.laneTitle; }
      cellsOf(header).forEach(function (cell) { cell.classList.toggle('pi-lane--collapsed', on); });
    });
  }

  // The refresh replaces the grid, so the rows are collapsed again afterwards.
  function schedule() {
    if (scheduled) { return; }
    scheduled = true;
    window.requestAnimationFrame(applyRows);
  }

  function applyCompact() {
    var on = read(COMPACT_KEY) === '1';
    var box = toggle();
    if (box) { box.checked = on; }
    var root = board();
    if (root) { root.classList.toggle('pi-board--compact', on); }
  }

  // The dependency lines follow the cards: they redraw on a resize.
  function redrawLines() { window.dispatchEvent(new Event('resize')); }

  function flip(header) {
    var key = keyOf(header);
    if (key === null) { return; }
    var keys = collapsedRows();
    var index = keys.indexOf(key);
    if (index === -1) { keys.push(key); } else { keys.splice(index, 1); }
    write(ROWS_KEY, JSON.stringify(keys));
    applyRows();
    redrawLines();
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var header = e.target.closest('.pi-board__team');
    if (header && !e.target.closest('a, button')) { flip(header); }
  });

  document.addEventListener('keydown', function (e) {
    if ((e.key === 'Enter' || e.key === ' ') && e.target.classList && e.target.classList.contains('pi-lane-toggle')) {
      e.preventDefault();
      flip(e.target);
    }
  });

  document.addEventListener('change', function (e) {
    if (e.target && e.target.id === 'pi-board-compact-toggle') {
      write(COMPACT_KEY, e.target.checked ? '1' : '0');
      applyCompact();
      redrawLines();
    }
  });

  document.addEventListener('DOMContentLoaded', function () {
    applyCompact();
    applyRows();
    var root = board();
    if (root) { new MutationObserver(schedule).observe(root, { childList: true }); }
  });
})();
