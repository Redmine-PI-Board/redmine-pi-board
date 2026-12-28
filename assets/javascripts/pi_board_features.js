// The feature panel: selecting a PI-Feature highlights its cards and
// dims the others; the panel follows the board's data.
(() => {
  'use strict';

  let selected = null; // id of the selected feature

  const panel = () => document.getElementById('pi-board-features');

  // With a feature selected, the board dims every card outside it. The class sits on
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

  // Draws the features in rank order; one whose data is the same object keeps its element.
  const items = new Map();
  const draw = (root, data) => {
    const { el, feature } = window.PiBoard.render;
    const nodes = data.backlog.features.map((id, index) => {
      const value = data.features[id];
      if (items.get(id)?.value !== value) { items.set(id, { value, node: feature(value, data) }); }
      const { node } = items.get(id);
      node.dataset.rankIndex = String(index);
      return node;
    });
    root.replaceChildren(nodes.length ? el('ul', { class: 'pi-features' }, nodes)
      : el('p', { class: 'nodata', text: data.texts.features_empty }));
  };

  // The board's data brings the panel along; the selected feature's cards may be new ones.
  document.addEventListener('pi-board:rendered', (e) => {
    if (panel()) { draw(panel(), e.detail.data); }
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
