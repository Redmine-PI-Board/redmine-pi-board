// The feature panel (PB-401): selecting a PI-Feature highlights its cards and
// dims the others (PB-405); the panel follows the board's data.
(() => {
  'use strict';

  let selected = null; // id of the selected feature

  const panel = () => document.getElementById('pi-board-features');

  // With a feature selected, the board dims every card outside it (PB-405). The class sits on
  // #pi-board itself, which a refresh keeps, so new cards are dimmed too.
  const markBoard = (on) => document.getElementById('pi-board')?.classList.toggle('pi-board--feature-selected', on);

  const clearHighlight = () => {
    document.querySelectorAll('.pi-card--feature').forEach((card) => card.classList.remove('pi-card--feature'));
  };

  // Marks the selected feature in the panel and highlights its cards on the
  // board, in the feature's color. Runs again whenever the board or the panel
  // is replaced, so the selection survives a refresh.
  const apply = () => {
    clearHighlight();
    const root = panel();
    if (!root) { markBoard(false); return; }
    let found = false;
    root.querySelectorAll('.pi-feature').forEach((item) => {
      const on = selected !== null && item.dataset.featureId === selected;
      item.classList.toggle('pi-feature--selected', on);
      item.querySelector('.pi-feature__select')?.setAttribute('aria-pressed', on ? 'true' : 'false');
      if (!on) { return; }
      found = true;
      (item.dataset.taskIds || '').split(',').filter(Boolean).forEach((id) => {
        document.querySelector(`.pi-card[data-issue-id="${id}"]`)?.classList.add('pi-card--feature');
      });
    });
    if (selected !== null && !found) { selected = null; }
    markBoard(selected !== null);
  };

  // The board's data brings the panel along (PB-908): take it over when it
  // changed, and highlight the selected feature's cards, which may be new ones.
  let shown = null;
  document.addEventListener('pi-board:rendered', (e) => {
    const html = e.detail.data.panels.features;
    const root = panel();
    if (root && html !== null && html !== shown) {
      root.innerHTML = html;
      shown = html;
    }
    apply();
  });

  document.addEventListener('click', (e) => {
    const button = e.target.closest?.('.pi-feature__select');
    if (!button) { return; }
    const id = button.closest('.pi-feature').dataset.featureId;
    selected = selected === id ? null : id;
    apply();
  });

  // Escape ends the highlight, unless a dialog is open: there it closes the dialog.
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape' || selected === null || e.defaultPrevented) { return; }
    if (document.querySelector('dialog[open]')) { return; }
    selected = null;
    apply();
  });
})();
