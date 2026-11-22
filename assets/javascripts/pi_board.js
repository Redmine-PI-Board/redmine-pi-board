(function () {
  'use strict';
  var dragged = null;
  var origin = null;

  function board() { return document.getElementById('pi-board'); }

  function rankable() { return board() && board().dataset.rankable === 'true'; }

  function showMessage(text) {
    var box = document.querySelector('.pi-board-message');
    if (!box) { return; }
    box.textContent = text;
    box.hidden = false;
  }

  function hideMessage() {
    var box = document.querySelector('.pi-board-message');
    if (box) { box.hidden = true; }
  }

  // A cell of the grid or the PI backlog, if it takes drops.
  function dropTarget(element) {
    var cell = element.closest && element.closest('.pi-cell, .pi-backlog');
    return cell && cell.dataset.dropTarget === 'true' ? cell : null;
  }

  function revert(card, from) {
    if (from.next && from.next.parentNode === from.parent) {
      from.parent.insertBefore(card, from.next);
    } else {
      from.parent.appendChild(card);
    }
  }

  // The card of the cell the dragged card would be put before at this height,
  // or null to put it at the end.
  function cardAfter(container, y) {
    var cards = Array.prototype.filter.call(container.querySelectorAll('.pi-card'), function (c) {
      return c !== dragged;
    });
    for (var i = 0; i < cards.length; i += 1) {
      var box = cards[i].getBoundingClientRect();
      if (y < box.top + box.height / 2) { return cards[i]; }
    }
    return null;
  }

  function clearDropMarks() {
    document.querySelectorAll('.pi-card--drop-before').forEach(function (c) {
      c.classList.remove('pi-card--drop-before');
    });
  }

  // Brings the grid up to the current state in Redmine if it changed (PB-908:
  // the server sends the board as data, pi_board_grid.js updates what changed),
  // and shows when the board was last checked. Skipped while a card is dragged
  // or saved, so nobody loses the card in their hand.
  function busy() { return dragged || document.querySelector('.pi-card--saving'); }

  // One check at a time; a refresh asked for meanwhile runs right after it.
  // A move makes the answers of checks started before it outdated.
  var checking = false;
  var again = false;
  var generation = 0;

  function refresh() {
    var root = board();
    if (!root || !root.dataset.gridUrl || busy()) { return; }
    if (checking) { again = true; return; }
    checking = true;
    var started = generation;
    var url = new URL(root.dataset.gridUrl, window.location.href);
    url.searchParams.set('version', root.dataset.version || '');
    fetch(url, {
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }
    }).then(function (response) {
      if (!response.ok) { return; }
      showUpdated();
      if (response.status === 204) { return; }
      return response.json().then(function (answer) {
        if (busy() || started !== generation) { return; }
        // The parts that changed since the version shown (PB-909), or the whole board.
        window.PiBoard.grid.show(answer.delta ? window.PiBoard.grid.merge(answer) : answer);
      });
    }).catch(function () {}).finally(function () {
      checking = false;
      if (again) { again = false; refresh(); }
    });
  }

  // The viewer's local time, as the server does not know the browser's zone.
  function showUpdated() {
    var updated = document.querySelector('.pi-board-updated time');
    if (updated) { updated.textContent = new Date().toLocaleTimeString(); }
  }

  function startPolling() {
    showUpdated();
    var root = board();
    var seconds = root ? parseInt(root.dataset.refreshInterval, 10) : 0;
    if (seconds > 0) {
      setInterval(function () { if (!document.hidden) { refresh(); } }, seconds * 1000);
    }
  }

  // position: undefined without a rank field, otherwise { after: card element
  // the dragged card was put before, or null for the end of the cell }.
  function persist(card, cell, from, position) {
    var token = document.querySelector('meta[name="csrf-token"]');
    var body = new URLSearchParams();
    body.set('pi', board().dataset.pi);
    if (cell.dataset.backlog) {
      body.set('backlog', '1');
    } else {
      body.set('team_id', cell.dataset.teamId);
      body.set('iteration_id', cell.dataset.iterationId);
    }
    if (cell.dataset.assigneeId !== undefined) { body.set('assignee_id', cell.dataset.assigneeId); }
    body.set('lock_version', card.dataset.lockVersion);
    if (position) { body.set('after_id', position.after ? position.after.dataset.issueId : ''); }
    card.classList.add('pi-card--saving');
    generation += 1;

    fetch(card.dataset.moveUrl, {
      method: 'PATCH',
      credentials: 'same-origin',
      headers: {
        'Accept': 'application/json',
        'X-CSRF-Token': token ? token.content : '',
        'X-Requested-With': 'XMLHttpRequest'
      },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(''); }
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
      });
    }).then(function () {
      hideMessage();
    }).catch(function (err) {
      revert(card, from);
      showMessage(err.message || board().dataset.moveError);
    }).finally(function () {
      card.classList.remove('pi-card--saving');
      // The new loads, ranks and lock versions, and after a conflict the other change.
      refresh();
    });
  }

  document.addEventListener('DOMContentLoaded', startPolling);

  document.addEventListener('click', function (e) {
    if (e.target.closest && e.target.closest('.pi-board-refresh')) { refresh(); }
  });

  document.addEventListener('change', function (e) {
    if (e.target.matches && e.target.matches('[data-pi-board-autosubmit]')) {
      e.target.form.submit();
    }
  });

  document.addEventListener('dragstart', function (e) {
    var card = e.target.closest && e.target.closest('.pi-card[data-move-url]');
    if (!card) { return; }
    dragged = card;
    origin = { cell: card.closest('.pi-cell'), parent: card.parentNode, next: card.nextSibling };
    card.classList.add('pi-card--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', card.dataset.issueId);
  });

  document.addEventListener('dragend', function () {
    if (dragged) { dragged.classList.remove('pi-card--dragging'); }
    dragged = null;
    origin = null;
    clearDropMarks();
    document.querySelectorAll('.pi-cell--over').forEach(function (c) {
      c.classList.remove('pi-cell--over');
    });
  });

  document.addEventListener('dragover', function (e) {
    var cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.add('pi-cell--over');
    if (rankable() && !cell.dataset.backlog) {
      clearDropMarks();
      var next = cardAfter(cell.querySelector('.pi-cell__cards'), e.clientY);
      if (next) { next.classList.add('pi-card--drop-before'); }
    }
  });

  document.addEventListener('dragleave', function (e) {
    var cell = dropTarget(e.target);
    if (cell && !cell.contains(e.relatedTarget)) {
      cell.classList.remove('pi-cell--over');
      clearDropMarks();
    }
  });

  document.addEventListener('drop', function (e) {
    var cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.remove('pi-cell--over');
    clearDropMarks();
    var card = dragged;
    var from = origin;
    var backlog = !!cell.dataset.backlog;
    // On the backlog the card is not moved here: the refresh puts it under its feature.
    if (backlog && card.closest('.pi-backlog')) { return; }
    var container = backlog ? null : cell.querySelector('.pi-cell__cards');
    var next = container && rankable() ? cardAfter(container, e.clientY) : null;
    // Dropped where it already is (or into its own cell without ranks): nothing to save.
    var unchanged = next === card.nextElementSibling || (!next && !card.nextElementSibling);
    if (!backlog && cell === from.cell && (!rankable() || unchanged)) { return; }
    if (container) { container.insertBefore(card, next); }
    persist(card, cell, from, container && rankable() ? { after: next } : undefined);
  });
})();
