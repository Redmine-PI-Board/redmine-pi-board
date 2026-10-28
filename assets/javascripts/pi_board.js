(function () {
  'use strict';
  var dragged = null;

  document.addEventListener('change', function (e) {
    if (e.target.matches && e.target.matches('[data-pi-board-autosubmit]')) {
      e.target.form.submit();
    }
  });

  document.addEventListener('dragstart', function (e) {
    var card = e.target.closest && e.target.closest('.pi-card');
    if (!card) { return; }
    dragged = card;
    card.classList.add('pi-card--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', card.dataset.issueId);
  });

  document.addEventListener('dragend', function () {
    if (dragged) { dragged.classList.remove('pi-card--dragging'); }
    dragged = null;
    document.querySelectorAll('.pi-cell--over').forEach(function (c) { c.classList.remove('pi-cell--over'); });
  });

  document.addEventListener('dragover', function (e) {
    var cell = dragged && e.target.closest('.pi-cell[data-drop-target]');
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.add('pi-cell--over');
  });

  document.addEventListener('dragleave', function (e) {
    var cell = e.target.closest && e.target.closest('.pi-cell[data-drop-target]');
    if (cell && !cell.contains(e.relatedTarget)) { cell.classList.remove('pi-cell--over'); }
  });

  document.addEventListener('drop', function (e) {
    var cell = dragged && e.target.closest('.pi-cell[data-drop-target]');
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.remove('pi-cell--over');
    cell.querySelector('.pi-cell__cards').appendChild(dragged);
    // Noch nicht persistent (Schritt 4)
    console.log('Issue', dragged.dataset.issueId, '->', 'team', cell.dataset.teamId,
                'iteration', cell.dataset.iterationId || 'unplanned');
  });
})();