(function () {
  'use strict';
  var selected = null;   // id of the selected feature
  var refreshTimer = null;

  function panel() { return document.getElementById('pi-board-features'); }
  function board() { return document.getElementById('pi-board'); }

  // With a feature selected, the board dims every card outside it (PB-405). The class sits on
  // #pi-board itself, which a refresh keeps, so new cards are dimmed too.
  function markBoard(on) {
    var root = board();
    if (root) { root.classList.toggle('pi-board--feature-selected', on); }
  }

  function clearHighlight() {
    document.querySelectorAll('.pi-card--feature').forEach(function (card) {
      card.classList.remove('pi-card--feature');
    });
  }

  // Marks the selected feature in the panel and highlights its cards on the
  // board, in the feature's color. Runs again whenever the board or the panel
  // is replaced, so the selection survives a refresh.
  function apply() {
    clearHighlight();
    var root = panel();
    if (!root) { markBoard(false); return; }
    var found = false;
    root.querySelectorAll('.pi-feature').forEach(function (item) {
      var on = selected !== null && item.dataset.featureId === selected;
      item.classList.toggle('pi-feature--selected', on);
      var button = item.querySelector('.pi-feature__select');
      if (button) { button.setAttribute('aria-pressed', on ? 'true' : 'false'); }
      if (!on) { return; }
      found = true;
      (item.dataset.taskIds || '').split(',').filter(Boolean).forEach(function (id) {
        var card = document.querySelector('.pi-card[data-issue-id="' + id + '"]');
        if (card) {
          card.classList.add('pi-card--feature');
        }
      });
    });
    if (selected !== null && !found) { selected = null; }
    markBoard(selected !== null);
  }

  function refreshPanel() {
    var root = panel();
    if (!root || !root.dataset.featuresUrl) { return; }
    fetch(root.dataset.featuresUrl, {
      credentials: 'same-origin',
      headers: { 'X-Requested-With': 'XMLHttpRequest' }
    }).then(function (response) {
      return response.ok ? response.text() : null;
    }).then(function (html) {
      if (html !== null) {
        root.innerHTML = html;
        apply();
      }
    }).catch(function () {});
  }

  // The board replaces its grid, i.e. the direct children of #pi-board, when
  // someone changed something: highlight the new cards and take over the panel
  // that came with the grid (PB-907); without one, load the panel.
  function observeBoard() {
    var root = board();
    if (!root) { return; }
    new MutationObserver(function () {
      var fresh = root.querySelector('template#pi-board-features-fresh');
      if (fresh && panel()) {
        panel().innerHTML = fresh.innerHTML;
        apply();
        return;
      }
      apply();
      clearTimeout(refreshTimer);
      refreshTimer = setTimeout(refreshPanel, 300);
    }).observe(root, { childList: true });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var button = e.target.closest('.pi-feature__select');
    if (!button) { return; }
    var id = button.closest('.pi-feature').dataset.featureId;
    selected = selected === id ? null : id;
    apply();
  });

  // Escape ends the highlight, unless a dialog is open: there it closes the dialog.
  document.addEventListener('keydown', function (e) {
    if (e.key !== 'Escape' || selected === null || e.defaultPrevented) { return; }
    if (document.querySelector('dialog[open]')) { return; }
    selected = null;
    apply();
  });

  document.addEventListener('DOMContentLoaded', function () {
    observeBoard();
    apply();
  });
})();
