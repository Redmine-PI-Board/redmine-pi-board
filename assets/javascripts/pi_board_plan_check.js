// The plan check: the findings of the board's data, listed by check and narrowed to a team and an iteration;
// "Show on the board" scrolls to what a finding is about and highlights it. A finding about a task comes with its
// card, the others with the data's plan check (PiBoardData). The list is drawn while its tab is visible; the number
// of findings is always shown.
(() => {
  'use strict';

  const { el, counted, urlOf } = window.PiBoard.render;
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
    // A card behind "+ n more", in a collapsed row or in a collapsed team is opened first.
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

  // The findings about a card: { id, text, target, group: [place among the groups, person, name], place }. place: the
  // team and iteration the filter compares, empty for a card the board does not show.
  const ofCard = (card, data) => {
    const t = data.texts;
    const at = window.PiBoard.grid.places().get(card.id);
    const group = [at ? at.column : -1, card.assignee === t.unassigned ? '' : card.assignee,
                   `${card.assignee}, ${at ? data.columns[at.column].name : t.unplanned}`];
    const place = at?.shown ? { team: at.teamId, iteration: at.iterationId } : {};
    const target = { issueId: card.id };
    return card.findings.map(([kind, text]) => [kind, { id: card.id, text: text || card.subject, target, group, place }]);
  };

  // One of the others. A person's cell is in the team of their first lane.
  const ofPlan = ({ kind, id, text, target: at, group }, data) => {
    const target = at && { issueId: at.issue_id, teamId: at.team_id, assigneeId: at.assignee_id, iterationId: at.iteration_id };
    const lane = at?.assignee_id && data.rows.find((row) => row.cells?.[0].assignee_id === String(at.assignee_id));
    const place = at?.assignee_id && !lane ? {} : { team: lane ? lane.cells[0].team_id : at?.team_id, iteration: at?.iteration_id };
    return [kind, { id, text, group, place, target }];
  };

  // The findings of each check, in the order of the checks and of the issue numbers.
  const findingsOf = (data) => {
    const checks = new Map(data.texts.checks.map(([kind]) => [kind, []]));
    [...Object.values(data.cards).flatMap((card) => ofCard(card, data)), ...data.plan_check.map((finding) => ofPlan(finding, data))]
      .forEach(([kind, finding]) => checks.get(kind).push(finding));
    checks.forEach((findings) => findings.sort((a, b) => (a.id || 0) - (b.id || 0)));
    return [...checks].filter(([, findings]) => findings.length);
  };

  // What the list shows: { data, checks, count }, and whether it is drawn.
  let now = null;
  let known = '';
  let drawn = false;

  const item = (finding, kind, data) => {
    const t = data.texts;
    const button = (type, text, extra) => el('button', { class: `pi-plan-check__${type}`, text, attrs: { type: 'button' }, data: extra });
    return el('li', { class: 'pi-plan-check__finding', data: finding.target }, [
      finding.id && el('a', { text: `#${finding.id}`, attrs: { href: urlOf(data, 'issue', finding.id) } }), finding.id && ' ',
      finding.text,
      finding.target && ' ', finding.target && button('show', t.show),
      kind === 'no_tasks' && ' ', kind === 'no_tasks' && button('breakdown', t.breakdown, { breakdown: finding.id })
    ]);
  };

  // The findings of a check: the tasks of one person in one iteration are folded into a group, the rest is listed below.
  const listsOf = (findings, kind, data) => {
    const list = (some) => el('ul', { class: 'pi-plan-check__findings' }, some.map((finding) => item(finding, kind, data)));
    const groups = new Map();
    findings.forEach((finding) => { const name = finding.group?.[2]; groups.set(name, [...(groups.get(name) || []), finding]); });
    const several = (name) => name !== undefined && groups.get(name).length > 1;
    const rest = findings.filter((finding) => !several(finding.group?.[2]));
    return [
      ...[...groups].filter(([name]) => several(name))
        .sort(([, [{ group: a }]], [, [{ group: b }]]) => a[0] - b[0] || (a[1] < b[1] ? -1 : 1))
        .map(([name, members]) => el('details', { class: 'pi-plan-check__group' },
          [el('summary', { text: `${name} (${members.length})` }), list(members)])),
      rest.length > 0 && list(rest)
    ].filter(Boolean);
  };

  // A check folds with a click on its heading; with more than 50 findings all start folded. The
  // folded checks are kept by kind, so a refresh does not open them again.
  const FOLD_ALL_ABOVE = 50;
  let folded = null; // the kinds folded; null until the first findings decide
  const toggleFold = (kind) => {
    if (folded.has(kind)) { folded.delete(kind); } else { folded.add(kind); }
    draw();
  };
  document.addEventListener('click', (e) => {
    const heading = e.target.closest?.('#pi-board-plan-check .pi-plan-check__check');
    if (heading) { toggleFold(heading.dataset.kind); }
  });
  document.addEventListener('keydown', (e) => {
    const heading = e.target.closest?.('#pi-board-plan-check .pi-plan-check__check');
    if (heading && (e.key === 'Enter' || e.key === ' ')) { e.preventDefault(); toggleFold(heading.dataset.kind); }
  });

  // The findings of one team and one iteration; one without a place on the board is left out while either is chosen.
  const teamSelect = () => document.getElementById('pi-plan-check-team');
  const iterationSelect = () => document.getElementById('pi-plan-check-iteration');
  const chosen = ({ place }) => {
    const team = teamSelect()?.value || '';
    const iteration = iterationSelect()?.value || '';
    return (team === '' || String(place.team || '') === team) && (iteration === '' || String(place.iteration || '') === iteration);
  };
  const fillOptions = (select, options) => {
    if (!select) { return; }
    const before = select.value;
    const wanted = JSON.stringify(options);
    if (select.dataset.options !== wanted) {
      select.dataset.options = wanted;
      [...select.options].slice(1).forEach((option) => option.remove());
      options.forEach(([id, text]) => select.add(new Option(text, id)));
    }
    select.value = options.some(([id]) => id === before) ? before : '';
  };
  const teamsOf = (data) => {
    const teams = new Map();
    data.rows.forEach((row) => {
      const id = row.type === 'group' ? row.team_id : (row.cells && row.cells[0] && row.cells[0].team_id);
      if ((row.type === 'group' || row.type === 'team') && id) { teams.set(String(id), row.name); }
    });
    return [...teams];
  };
  document.addEventListener('change', (e) => {
    if (e.target.matches?.('#pi-plan-check-team, #pi-plan-check-iteration')) { draw(); }
  });

  // Draws the list as it is now: every check that has findings with what the filter leaves of it.
  const draw = () => {
    const root = panel();
    if (!root || !now || root.closest('[hidden], .pi-board-layout--side-closed')) { drawn = false; return; }
    drawn = true;
    const { data, checks, count } = now;
    const t = data.texts;
    const names = new Map(t.checks);
    const open = new Set([...root.querySelectorAll('.pi-plan-check__group[open] > summary')].map((summary) => summary.textContent));
    const focused = root.contains(document.activeElement) ? document.activeElement.dataset.kind : null;
    root.replaceChildren(
      el('summary', { class: 'pi-plan-check__summary' }, [`${t.plan_check}: `,
        el('span', { class: ['pi-plan-check__count', count > 0 && 'pi-plan-check__count--findings'], text: countText(now) })]),
      ...checks.flatMap(([kind, findings]) => {
        const shown = findings.filter(chosen);
        const fold = folded.has(kind);
        return [el('h4', { class: ['pi-plan-check__check', fold && 'pi-plan-check__check--folded'], text: `${names.get(kind)} (${shown.length})`,
                           data: { kind }, attrs: { tabindex: 0, 'aria-expanded': !fold } }),
                ...(fold ? [] : listsOf(shown, kind, data))];
      })
    );
    root.querySelectorAll('.pi-plan-check__group > summary').forEach((summary) => { summary.parentNode.open = open.has(summary.textContent); });
    if (focused) { root.querySelector(`.pi-plan-check__check[data-kind=${value(focused)}]`)?.focus(); }
  };

  // The number of findings in the toolbar, where a click opens the plan check tab, and in that tab (pi_board_side.js).
  const countText = ({ data, count }) => (count ? counted(data.texts.plan_check_count, count) : data.texts.plan_check_none);
  const showCount = () => {
    const button = document.getElementById('pi-board-findings');
    if (button) {
      button.hidden = false;
      button.classList.toggle('pi-board-findings--none', !now.count);
      button.textContent = now.count ? countText(now) : button.dataset.none;
    }
    const badge = document.getElementById('pi-side-count');
    if (badge) { badge.textContent = now.count || ''; }
  };

  // The board's data brings the findings along; the list is drawn again only when it differs.
  document.addEventListener('pi-board:rendered', (e) => {
    const { data } = e.detail;
    const checks = findingsOf(data);
    now = { data, checks, count: checks.reduce((sum, [, findings]) => sum + findings.length, 0) };
    folded ||= new Set(now.count > FOLD_ALL_ABOVE ? data.texts.checks.map(([kind]) => kind) : []);
    fillOptions(teamSelect(), teamsOf(data));
    fillOptions(iterationSelect(), data.columns.map((column) => [String(column.id), column.name]));
    showCount();
    const text = JSON.stringify(checks);
    if (text !== known || !drawn) { draw(); }
    known = text;
  });

  // draw: for whoever makes the panel visible.
  window.PiBoard.planCheck = { draw: () => { if (!drawn) { draw(); } } };
})();
