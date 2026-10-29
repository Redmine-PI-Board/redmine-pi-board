(function () {
  'use strict';
  var dragged = null;
  var origin = null;

  function board() { return document.getElementById('pi-board'); }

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

  function dropTarget(element) {
    var cell = element.closest && element.closest('.pi-cell');
    return cell && cell.dataset.dropTarget === 'true' ? cell : null;
  }

  function revert(card, from) {
    if (from.next && from.next.parentNode === from.parent) {
      from.parent.insertBefore(card, from.next);
    } else {
      from.parent.appendChild(card);
    }
  }

  // Replaces the grid with the current state from Redmine if it changed, and
  // shows when the board was last checked. Skipped while a card is dragged or
  // saved, so nobody loses the card in their hand.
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
    url.searchParams.set('stamp', root.dataset.stamp || '');
    fetch(url, {
      credentials: 'same-origin',
      headers: { 'X-Requested-With': 'XMLHttpRequest' }
    }).then(function (response) {
      if (!response.ok) { return; }
      showUpdated();
      if (response.status === 204) { return; }
      return response.text().then(function (html) {
        if (busy() || started !== generation) { return; }
        root.innerHTML = html;
        root.dataset.stamp = response.headers.get('X-Pi-Board-Stamp') || '';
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

  function persist(card, cell, from) {
    var token = document.querySelector('meta[name="csrf-token"]');
    var body = new URLSearchParams();
    body.set('pi', board().dataset.pi);
    body.set('team_id', cell.dataset.teamId);
    body.set('iteration_id', cell.dataset.iterationId);
    body.set('lock_version', card.dataset.lockVersion);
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
      // The new loads and lock versions, and after a conflict the other change.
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
    document.querySelectorAll('.pi-cell--over').forEach(function (c) {
      c.classList.remove('pi-cell--over');
    });
  });

  document.addEventListener('dragover', function (e) {
    var cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.add('pi-cell--over');
  });

  document.addEventListener('dragleave', function (e) {
    var cell = dropTarget(e.target);
    if (cell && !cell.contains(e.relatedTarget)) { cell.classList.remove('pi-cell--over'); }
  });

  document.addEventListener('drop', function (e) {
    var cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.remove('pi-cell--over');
    var card = dragged;
    var from = origin;
    if (cell === from.cell) { return; }
    cell.querySelector('.pi-cell__cards').appendChild(card);
    persist(card, cell, from);
  });
})();
