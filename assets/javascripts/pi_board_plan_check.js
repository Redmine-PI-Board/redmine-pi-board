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
    // A card behind "+ n more", in a collapsed row or in a collapsed team is opened first (PB-217).
    if (element.matches('.pi-card')) { window.PiBoard.layout?.reveal(element); }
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

  // PB-220: a check folds with a click on its heading; with more than 50 findings all start folded. The
  // folded checks are kept by kind, so a refresh does not open them again.
  const FOLD_ALL_ABOVE = 50;
  let folded = null; // the kinds folded; null until the first drawing decides
  const followers = (heading) => {
    const nodes = [];
    for (let node = heading.nextElementSibling; node && !node.matches('.pi-plan-check__check'); node = node.nextElementSibling) {
      nodes.push(node);
    }
    return nodes;
  };
  const applyFolds = (root) => {
    root.querySelectorAll('.pi-plan-check__check').forEach((heading) => {
      const fold = folded.has(heading.dataset.kind);
      heading.classList.toggle('pi-plan-check__check--folded', fold);
      heading.setAttribute('aria-expanded', fold ? 'false' : 'true');
      heading.tabIndex = 0;
      followers(heading).forEach((node) => node.classList.toggle('pi-plan-check__folded', fold));
    });
  };
  const toggleFold = (heading) => {
    if (folded.has(heading.dataset.kind)) { folded.delete(heading.dataset.kind); } else { folded.add(heading.dataset.kind); }
    applyFolds(panel());
  };
  document.addEventListener('click', (e) => {
    const heading = e.target.closest?.('#pi-board-plan-check .pi-plan-check__check');
    if (heading) { toggleFold(heading); }
  });
  document.addEventListener('keydown', (e) => {
    const heading = e.target.closest?.('#pi-board-plan-check .pi-plan-check__check');
    if (heading && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); toggleFold(heading); }
  });

  // PB-220: the findings of one team and one iteration. A finding names its team and iteration, or its card
  // on the board does; one the board does not show is left out while a filter is chosen.
  const teamSelect = () => document.getElementById('pi-plan-check-team');
  const iterationSelect = () => document.getElementById('pi-plan-check-iteration');
  const placeOf = (finding) => {
    const d = finding.dataset;
    let { teamId, iterationId } = d;
    const element = (d.issueId || d.assigneeId) ? target(finding) : null;
    const where = element && (element.closest('.pi-cell, .pi-board__team-load') || element);
    if (where) {
      teamId = teamId || where.dataset.teamId;
      iterationId = iterationId || where.dataset.iterationId;
    }
    return { teamId: teamId || '', iterationId: iterationId || '' };
  };
  const fillOptions = (select, options) => {
    if (!select) { return; }
    const chosen = select.value;
    const wanted = JSON.stringify(options);
    if (select.dataset.options !== wanted) {
      select.dataset.options = wanted;
      [...select.options].slice(1).forEach((option) => option.remove());
      options.forEach(([value, text]) => select.add(new Option(text, value)));
    }
    select.value = options.some(([value]) => value === chosen) ? chosen : '';
  };
  const teamsOf = (data) => {
    const teams = new Map();
    data.rows.forEach((row) => {
      const id = row.type === 'group' ? row.team_id : (row.cells && row.cells[0] && row.cells[0].team_id);
      if ((row.type === 'group' || row.type === 'team') && id) { teams.set(String(id), row.name); }
    });
    return [...teams];
  };
  const applyFilter = (root) => {
    const team = teamSelect() ? teamSelect().value : '';
    const iteration = iterationSelect() ? iterationSelect().value : '';
    root.querySelectorAll('.pi-plan-check__finding').forEach((finding) => {
      const place = placeOf(finding);
      finding.hidden = (team !== '' && place.teamId !== team) || (iteration !== '' && place.iterationId !== iteration);
    });
    root.querySelectorAll('.pi-plan-check__group').forEach((group) => {
      group.hidden = !group.querySelector('.pi-plan-check__finding:not([hidden])');
    });
    root.querySelectorAll('.pi-plan-check__check').forEach((heading) => {
      const shown = followers(heading).reduce((sum, node) => sum + node.querySelectorAll('.pi-plan-check__finding:not([hidden])').length, 0);
      heading.textContent = `${heading.dataset.label} (${shown})`;
    });
  };
  document.addEventListener('change', (e) => {
    if (e.target.matches?.('#pi-plan-check-team, #pi-plan-check-iteration') && panel()) { applyFilter(panel()); }
  });

  // The board's data brings the plan check along (PB-908). Only the content is
  // replaced, not the panel itself, so it stays open or closed.
  let shown = null;
  document.addEventListener('pi-board:rendered', (e) => {
    const { data } = e.detail;
    const html = data.panels.plan_check;
    const root = panel();
    fillOptions(teamSelect(), teamsOf(data));
    fillOptions(iterationSelect(), data.columns.map((column) => [String(column.id), column.name]));
    if (root && html !== null && html !== shown) {
      root.innerHTML = html;
      shown = html;
      showFindings(root);
      if (folded === null) {
        const many = root.querySelectorAll('.pi-plan-check__finding').length > FOLD_ALL_ABOVE;
        folded = new Set(many ? [...root.querySelectorAll('.pi-plan-check__check')].map((h) => h.dataset.kind) : []);
      }
      applyFolds(root);
    }
    // The cards may have moved: the place of a finding is looked up again.
    if (root) { applyFilter(root); }
  });
})();
