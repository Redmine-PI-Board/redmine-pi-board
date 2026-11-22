// The plan check panel (PB-801): taken over from the board's data after every change,
// and "Show on the board" scrolls to what a finding is about and highlights it.
(function () {
  'use strict';
  var highlightTimer = null;

  function panel() { return document.getElementById('pi-board-plan-check'); }

  function value(text) { return '"' + CSS.escape(text) + '"'; }

  // The card, the team's cell (teams view) or header (people view), or the
  // person's lane cell of a finding; null if the board does not show it, for
  // example because the lane filter hides it.
  function target(finding) {
    var d = finding.dataset;
    if (d.issueId) { return document.querySelector('.pi-card[data-issue-id=' + value(d.issueId) + ']'); }
    var iteration = '[data-iteration-id=' + value(d.iterationId || '') + ']';
    if (d.assigneeId) { return document.querySelector('.pi-cell[data-assignee-id=' + value(d.assigneeId) + ']' + iteration); }
    var team = '[data-team-id=' + value(d.teamId || '') + ']' + iteration;
    return document.querySelector('.pi-board__team-load' + team + ', .pi-cell:not(.pi-cell--lane)' + team);
  }

  function show(element) {
    document.querySelectorAll('.pi-plan-check-target').forEach(function (other) {
      other.classList.remove('pi-plan-check-target');
    });
    element.scrollIntoView({ behavior: 'smooth', block: 'center', inline: 'center' });
    element.classList.add('pi-plan-check-target');
    clearTimeout(highlightTimer);
    highlightTimer = setTimeout(function () { element.classList.remove('pi-plan-check-target'); }, 4000);
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var button = e.target.closest('.pi-plan-check__show');
    var element = button && target(button.closest('.pi-plan-check__finding'));
    if (element) { show(element); }
  });

  // The board's data brings the plan check along (PB-908). Only the content is
  // replaced, not the panel itself, so it stays open or closed.
  var shown = null;
  document.addEventListener('pi-board:rendered', function (e) {
    var html = e.detail.data.panels.plan_check;
    var root = panel();
    if (root && html !== null && html !== shown) {
      root.innerHTML = html;
      shown = html;
    }
  });
})();
