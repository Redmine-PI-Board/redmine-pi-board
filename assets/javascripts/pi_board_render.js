// Draws the parts of the board from its data (PiBoardData). Pure
// functions: data in, elements out; pi_board_grid.js decides what to draw and
// when. The markup is the board's contract with its stylesheet and its other
// scripts (classes and data attributes), so it must not change by accident.
//
// Everything a user typed (subjects, names, tags) goes into the page as text,
// never as HTML, so it can never become markup: elements are built with the DOM
// and text is set with textContent (OWASP DOM based XSS prevention). URLs come
// from the server's route helpers.
(() => {
  'use strict';

  // el('span', { class: ['a', cond && 'b'], text: 'x', data: { issueId: 1 } }, [children])
  // props: class (string or list, falsy entries skipped), text, attrs, data, style
  // (custom properties too). Attributes and data entries that are null or
  // undefined are left out; children that are null, undefined or false too.
  const el = (tag, props = {}, children = []) => {
    const node = document.createElement(tag);
    const classes = [].concat(props.class || []).filter(Boolean);
    if (classes.length) { node.className = classes.join(' '); }
    if (props.text !== undefined && props.text !== null) { node.textContent = String(props.text); }
    Object.entries(props.attrs || {}).forEach(([name, value]) => {
      if (value !== null && value !== undefined) { node.setAttribute(name, String(value)); }
    });
    Object.entries(props.data || {}).forEach(([name, value]) => {
      if (value !== null && value !== undefined) { node.dataset[name] = String(value); }
    });
    Object.entries(props.style || {}).forEach(([name, value]) => {
      if (value !== null && value !== undefined) { node.style.setProperty(name, String(value)); }
    });
    children.forEach((child) => {
      if (child !== null && child !== undefined && child !== false) { node.append(child); }
    });
    return node;
  };

  // A small symbol with a text for screen readers and a tooltip.
  // An icon says what it means in the board's tooltip (pi_board_tip.js), also on keyboard focus.
  const icon = (modifier, symbol, label, tip = label) =>
    el('span', { class: ['pi-card__icon', `pi-card__icon--${modifier}`], text: symbol, data: { tip },
                 attrs: { role: 'img', tabindex: 0, 'aria-label': label } });

  // The tags of a card: a few in a compact form; the others in a tooltip that
  // pi_board_tip.js shows on hover and keyboard focus, so the card keeps its height.
  const tags = (names, shown) => {
    if (!names.length) { return null; }
    const more = names.slice(shown);
    return el('span', { class: 'pi-card__tags', data: more.length ? { tip: more.join(', ') } : {},
                        attrs: { tabindex: 0, role: 'group', 'aria-label': names.join(', ') } }, [
      ...names.slice(0, shown).map((name) => el('span', { class: 'pi-card__tag', text: name })),
      more.length ? el('span', { class: ['pi-card__tag', 'pi-card__tag--count'], text: `+${more.length}` }) : null
    ]);
  };

  // A text of the board with a number: { one, other } from the server, %{count} replaced.
  const counted = (text, count) => (count === 1 ? text.one : text.other).replace('%{count}', String(count));

  // A card's URL from the board's pattern (PiBoardData#card_urls),
  // or null without a pattern.
  const cardUrl = (board, kind, id) => {
    const pattern = board.urls[kind];
    return pattern ? pattern.replace(board.urls.id, String(id)) : null;
  };

  // "05.04.2027 – 06.04.2027" → "05.04 – 06.04" and "2027-04-05" → "04-05": the iteration
  // header already shows the year. The full dates stay in the tooltip.
  const shortDates = (text) => (text || '').replace(/\b(19|20)\d\d[-/. ]|[-/. ](19|20)\d\d\b/g, '');

  // A card: an ordinary Redmine issue. Without "Edit program board" it has no
  // move URL and cannot be dragged. It takes the keyboard focus: Enter opens its Task tab,
  // Enter and Space select its lines.
  const card = (c, board) => {
    const t = board.texts;
    const deps = c.dependencies;
    return el('div', {
      class: ['pi-card', c.closed && 'pi-card--closed', c.warnings.length > 0 && 'pi-card--warning',
              c.cautions.length > 0 && 'pi-card--caution',
              c.spillover && 'pi-card--expected-spillover', c.color ? 'pi-card--featured' : 'pi-card--no-feature'],
      attrs: { draggable: board.editable, tabindex: 0 },
      style: { '--pi-feature-color': c.color },
      // The tooltip carries what the compact card and the overview leave out.
      data: { tip: `#${c.id} ${c.subject}\n${[c.status, c.assignee, c.estimate].filter(Boolean).join(' · ')}`,
              issueId: c.id, lockVersion: c.lock_version, match: c.match ? 'true' : null,
              moveUrl: cardUrl(board, 'move', c.id), panelUrl: cardUrl(board, 'panel', c.id) }
    }, [
      el('span', { class: 'pi-card__head' }, [
        el('a', { class: 'pi-card__id', text: `#${c.id}`, attrs: { href: cardUrl(board, 'issue', c.id) } }),
        c.overlap && icon('overlap', '↦', t.may_overlap),
        c.warnings.length > 0 && icon('warning', '⚠', c.warnings.join(' '), c.warnings.join('\n')),
        c.cautions.length > 0 && icon('caution', '⇄', c.cautions.join(' '), c.cautions.join('\n')),
        !c.color && icon('no-feature', '◇', t.no_feature),
        c.closed && icon('done', '✓', t.done)
      ]),
      el('span', { class: 'pi-card__subject', text: c.subject }),
      tags(c.tags, board.tags_shown),
      c.spillover && el('span', { class: 'pi-card__spillover', text: c.spillover }),
      el('span', { class: 'pi-card__meta' }, [
        el('span', { class: 'pi-card__estimate', text: c.estimate }),
        c.forecast && el('span', { class: 'pi-card__forecast', text: shortDates(c.forecast),
                                   data: { tip: `${t.forecast}: ${c.forecast}` } }),
        // The dependencies sit in the second line, only when there are any.
        (deps.predecessors > 0 || deps.successors > 0) && el('button', {
          class: ['pi-card__deps', 'pi-card__deps--set'],
          // Only what is set: "←1", "→2" or "←1 →2".
          text: [deps.predecessors > 0 && `←${deps.predecessors}`, deps.successors > 0 && `→${deps.successors}`].filter(Boolean).join(' '),
          attrs: { type: 'button', title: t.dependencies, 'aria-label': `${t.dependencies}: ${deps.label}` },
          data: { dependenciesUrl: cardUrl(board, 'dependencies', c.id), predecessors: deps.predecessors,
                  successors: deps.successors }
        }),
        el('span', { class: 'pi-card__status', text: c.status }),
        c.priority && el('span', { class: 'pi-card__priority', text: c.priority, attrs: { title: t.priority } }),
        el('span', { class: 'pi-card__assignee', text: c.assignee_initials, attrs: { title: c.assignee } })
      ]),
      c.carry_over && el('button', { class: 'pi-card__carry-over', text: c.carry_over.text,
                                     attrs: { type: 'button', title: c.carry_over.title },
                                     data: { carryOverUrl: cardUrl(board, 'carry_over', c.id), confirm: c.carry_over.confirm } })
    ]);
  };

  // The load of a cell, a lane or a team against its capacity.
  const load = (l) =>
    el('div', { class: ['pi-cell__load', l.over && 'pi-cell__load--over'], text: l.text, attrs: { title: l.title } }, [
      l.unestimated && el('span', { class: 'pi-cell__unestimated', text: ` ${l.unestimated}` }),
      l.percent !== null && l.percent !== undefined && el('span', { class: 'pi-cell__bar' }, [
        el('span', { class: 'pi-cell__bar-fill', style: { width: `${Math.min(l.percent, 100)}%` } })
      ])
    ]);

  // The absences of a person in an iteration, as bars at their dates.
  // A bar is a button for who may change its dates.
  const absences = (bars) => {
    if (!bars.length) { return null; }
    return el('div', { class: 'pi-cell__absences' }, bars.map((bar) => {
      const style = { left: `${bar.left}%`, width: `${bar.width}%` };
      if (!bar.edit) {
        return el('span', { class: 'pi-absence', style, attrs: { title: bar.label, role: 'img', 'aria-label': bar.label },
                            data: { absenceId: bar.id } });
      }
      const e = bar.edit;
      return el('button', { class: 'pi-absence', style, attrs: { type: 'button', title: bar.label, 'aria-label': bar.label },
                            data: { absenceId: bar.id, name: e.name, updateUrl: e.update_url, issueUrl: e.issue_url,
                                    lockVersion: e.lock_version, startDate: e.start_date, dueDate: e.due_date } });
    }));
  };

  // A cell: the cards of a team, or of a person (people view), in an iteration.
  // cards: the element that holds its cards, kept when only the cell's load changes.
  const cell = (c, board, cards = el('div', { class: 'pi-cell__cards' })) => {
    const lane = c.assignee_id !== undefined;
    return el('div', {
      class: ['pi-cell', lane && 'pi-cell--lane', c.locked && 'pi-cell--locked'],
      data: { teamId: c.team_id, iterationId: c.iteration_id, assigneeId: lane ? c.assignee_id : null,
              dropTarget: board.editable }
    }, [
      load(c.load),
      absences(c.absences),
      c.add_task && el('button', { class: 'pi-cell__add-task', text: '+', attrs: { type: 'button', title: board.texts.add_task, 'aria-label': board.texts.add_task },
                                   data: { teamId: c.team_id, iterationId: c.iteration_id, assigneeId: c.assignee_id || '' } }),
      cards
    ]);
  };

  // The header of an iteration; its button collapses the column (pi_board_layout.js sets its state).
  const columnHeader = (column, texts) =>
    el('div', { class: 'pi-board__header', data: { iterationId: column.id, name: column.name } }, [
      el('button', { class: 'pi-col-toggle', attrs: { type: 'button' } }),
      el('strong', { text: column.name }),
      column.locked && el('span', { class: 'pi-board__locked', text: '🔒',
                                    attrs: { role: 'img', 'aria-label': texts.locked, title: texts.locked } }),
      el('span', { text: column.dates }),
      // The public holidays of the iteration, one per line.
      ...(column.holidays || []).map((holiday) => el('span', { class: 'pi-board__holiday', text: holiday,
                                                               attrs: { title: texts.holiday } }))
    ]);

  // The releases of the PI above the teams.
  const milestones = (board) => {
    if (!board.milestones) { return []; }
    return [
      el('div', { class: 'pi-board__milestones-label', text: board.texts.milestones }),
      ...board.milestones.map((list, index) => el('div', { class: 'pi-board__milestones', data: { iterationId: board.columns[index].id } }, list.map((m) =>
        el('a', { class: 'pi-milestone', attrs: { href: m.url, title: m.title } }, [
          el('span', { text: '⚑', attrs: { 'aria-hidden': 'true' } }), ` ${m.name}`
        ]))))
    ];
  };

  // The header of a row: a team (teams view), or a person's lane (people view).
  const rowHeader = (row, texts) =>
    el('div', { class: ['pi-board__team', row.type === 'lane' && 'pi-board__lane'] }, [
      el('div', { class: 'pi-board__team-name' }, [
        el('span', { class: 'pi-board__team-label', text: row.name }),
        el('span', { class: 'pi-board__team-count', text: texts.cards, data: { label: texts.cards } }),
        row.absence && el('button', { class: 'pi-lane__absence', text: texts.absence_add, attrs: { type: 'button' },
                                      data: { userId: row.absence.user_id, name: row.absence.name } })
      ])
    ]);

  // A team's header in the people view, with the team's load per iteration.
  const groupHeader = (row) => el('div', { class: 'pi-board__team-header' }, [
    el('span', { class: 'pi-board__team-label', text: row.name }),
    el('span', { class: 'pi-board__team-count' })
  ]);

  const teamLoad = (row, board, index, l) =>
    el('div', { class: 'pi-board__team-load', data: { teamId: row.team_id, iterationId: board.columns[index].id } }, [load(l)]);

  // A PI-Feature of the PI backlog with its open tasks without an iteration.
  const backlogFeature = (f, texts) => {
    const draggable = Boolean(f.rank_url);
    return el('div', { class: 'pi-backlog__head', attrs: { draggable } }, [
      el('a', { class: 'pi-backlog__id', text: `#${f.id}`, attrs: { href: f.url } }),
      el('span', { class: 'pi-backlog__subject', text: f.subject }),
      el('button', { class: 'pi-backlog__breakdown', text: texts.breakdown, attrs: { type: 'button' },
                     data: { breakdownUrl: f.breakdown_url } }),
      f.priority && el('span', { class: 'pi-backlog__priority', text: f.priority, attrs: { title: texts.priority } }),
      f.spillover && el('span', { class: 'pi-backlog__pi', text: f.pi, attrs: { title: texts.other_pi } })
    ]);
  };

  // tasks: the element holding the group's cards (backlogTasks), filled by the caller.
  const backlogGroup = (g, texts, tasks) => {
    const f = g.feature;
    return el('div', {
      class: ['pi-backlog__feature', f && f.spillover && 'pi-backlog__feature--spillover', !f && 'pi-backlog__feature--none'],
      data: f ? { featureId: f.id, lockVersion: f.lock_version, rankUrl: f.rank_url } : {},
      style: { '--pi-feature-color': f ? f.color : null }
    }, [
      f ? backlogFeature(f, texts) : el('div', { class: 'pi-backlog__head', text: texts.backlog_no_feature }),
      tasks
    ]);
  };

  // The PI backlog. The whole backlog takes drops: a card dropped here loses its iteration.
  // groups: the elements of the groups.
  const backlog = (b, board, groups) =>
    el('section', { class: 'pi-backlog', attrs: { id: 'pi-backlog' }, data: { backlog: 'true', dropTarget: board.editable } }, [
      el('h3', { class: 'pi-backlog__title', text: board.texts.backlog }),
      b.add_features && el('p', { class: 'pi-backlog__actions' }, [
        el('button', { class: 'pi-backlog__add-feature', text: board.texts.add_feature, attrs: { type: 'button' } }),
        ' ',
        el('button', { class: 'pi-backlog__new-feature', text: board.texts.new_feature, attrs: { type: 'button' } })
      ]),
      !b.groups.length && el('p', { class: 'nodata', text: board.texts.backlog_empty }),
      ...groups
    ]);

  // The element that holds a backlog group's cards; with none, a note.
  const backlogTasks = (g, texts) =>
    el('div', { class: 'pi-backlog__tasks' }, [
      !g.cards.length && el('p', { class: 'pi-backlog__empty', text: texts.backlog_group_empty })
    ]);

  window.PiBoard = Object.assign(window.PiBoard || {}, {
    render: { el, counted, card, cell, columnHeader, milestones, rowHeader, groupHeader, teamLoad,
              backlog, backlogGroup, backlogTasks }
  });
})();
