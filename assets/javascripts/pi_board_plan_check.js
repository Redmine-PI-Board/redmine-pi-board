// The plan check panel (PB-801): taken over from the board's data after every change,
// and "Show on the board" scrolls to what a finding is about and highlights it.
(() => {
  'use strict';

  let highlightTimer = null;

  const panel = () => document.getElementById('pi-board-plan-check');
  const value = (text) => `"${CSS.escape(text)}"`;

  // The card, the team's cell (teams view) or header (people view), or the
  // person's lane cell of a finding; null if the board does not show it, for
  // example because the lane filter hides it.
  const target = (finding) => {
    const d = finding.dataset;
    if (d.issueId) { return document.querySelector(`.pi-card[data-issue-id=${value(d.issueId)}]`); }
    const iteration = `[data-iteration-id=${value(d.iterationId || '')}]`;
    if (d.assigneeId) { return document.querySelector(`.pi-cell[data-assignee-id=${value(d.assigneeId)}]${iteration}`); }
    const team = `[data-team-id=${value(d.teamId || '')}]${iteration}`;
    return document.querySelector(`.pi-board__team-load${team}, .pi-cell:not(.pi-cell--lane)${team}`);
  };

  const show = (element) => {
    document.querySelectorAll('.pi-plan-check-target').forEach((other) => other.classList.remove('pi-plan-check-target'));
    element.scrollIntoView({ behavior: 'smooth', block: 'center', inline: 'center' });
    element.classList.add('pi-plan-check-target');
    clearTimeout(highlightTimer);
    highlightTimer = setTimeout(() => element.classList.remove('pi-plan-check-target'), 4000);
  };

  document.addEventListener('click', (e) => {
    const button = e.target.closest?.('.pi-plan-check__show');
    const element = button && target(button.closest('.pi-plan-check__finding'));
    if (element) { show(element); }
  });

  // The number of findings is also shown in the toolbar (PB-218); a click opens the plan check.
  const showFindings = (root) => {
    const button = document.getElementById('pi-board-findings');
    if (!button) { return; }
    const count = root.querySelector('.pi-plan-check__count--findings');
    button.hidden = false;
    button.classList.toggle('pi-board-findings--none', !count);
    button.textContent = count ? count.textContent : button.dataset.none;
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest?.('#pi-board-findings')) { return; }
    const root = panel();
    if (!root) { return; }
    root.open = true;
    root.scrollIntoView({ block: 'start' });
  });

  // The board's data brings the plan check along (PB-908). Only the content is
  // replaced, not the panel itself, so it stays open or closed.
  let shown = null;
  document.addEventListener('pi-board:rendered', (e) => {
    const html = e.detail.data.panels.plan_check;
    const root = panel();
    if (root && html !== null && html !== shown) {
      root.innerHTML = html;
      shown = html;
      showFindings(root);
    }
  });
})();
