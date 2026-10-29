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

  // Replaces the loads of the cells the server reports as changed.
  function applyCells(cells) {
    (cells || []).forEach(function (c) {
      var cell = document.querySelector('.pi-cell[data-team-id="' + CSS.escape(c.team_id) +
                                        '"][data-iteration-id="' + CSS.escape(c.iteration_id) + '"]');
      var load = cell && cell.querySelector('.pi-cell__load');
      if (load) { load.outerHTML = c.html; }
    });
  }

  function persist(card, cell, from) {
    var token = document.querySelector('meta[name="csrf-token"]');
    var body = new URLSearchParams();
    body.set('pi', board().dataset.pi);
    body.set('team_id', cell.dataset.teamId);
    body.set('iteration_id', cell.dataset.iterationId);
    card.classList.add('pi-card--saving');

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
        return data;
      });
    }).then(function (data) {
      applyCells(data.cells);
      hideMessage();
    }).catch(function (err) {
      revert(card, from);
      showMessage(err.message || board().dataset.moveError);
    }).finally(function () {
      card.classList.remove('pi-card--saving');
    });
  }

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
