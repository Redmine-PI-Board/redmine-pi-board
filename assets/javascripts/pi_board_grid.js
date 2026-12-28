// The grid of the board, drawn in the browser from the data the server
// sends (PiBoardData): first from the page, after a change from the board's
// refresh (pi_board_refresh.js). An update only touches what changed: a card the server
// sent no new data for keeps its element, cards move between cells as elements, and only
// cells whose load, absences or "Add task" changed are drawn again. So a refresh
// keeps the scroll position of every cell and the focus, and the browser does a
// fraction of the work. Anything that changes the layout of the grid itself
// (iterations, lanes, the view) draws it anew.
//
// After every drawing, #pi-board fires "pi-board:rendered" with the data in
// event.detail.data; the panels, the layout and the search listen for it. A
// listener replaces its own part at once; one that reads what other listeners
// replace waits for a queueMicrotask, which runs after the whole event; one that
// measures or counts the grid waits for requestAnimationFrame, after the search
// has marked the cards. The lines (pi_board_lines.js) watch the DOM instead,
// because a drop moves cards without a drawing.
(() => {
  'use strict';

  const R = window.PiBoard.render; // pi_board_render.js, included before this script
  const json = (value) => JSON.stringify(value);

  // What the board shows now: the data, and the elements to update in place.
  let state = null;

  // Everything that decides the layout of the grid; when it changes, the grid is
  // drawn anew instead of updated.
  const layoutKey = (data) => json([
    data.people, data.editable, data.texts, data.columns, data.milestones, data.no_lanes,
    data.rows.map((row) => [row.type, row.key, row.name, row.absence])
  ]);

  // The element of a card: the one it has as long as its data is the same object, otherwise a new one.
  const cardNode = (data, id, cards) => {
    const value = data.cards[id];
    const known = cards.get(id);
    if (known && known.value === value) { return known.node; }
    const node = R.card(value, data);
    cards.set(id, { value, node });
    return node;
  };

  // Puts the cards in the container in the given order, moving only those that
  // are not in place yet. Elements left at the end belong elsewhere or to no card
  // any more: those of other cells are put into their cell when it is reached.
  const placeCards = (container, ids, data, cards) => {
    const shown = ids.filter((id) => !data.hidden.has(id));
    shown.forEach((id, index) => {
      const node = cardNode(data, id, cards);
      const current = container.children[index];
      if (current !== node) { container.insertBefore(node, current || null); }
    });
    while (container.children.length > shown.length) { container.lastElementChild.remove(); }
  };

  const shell = (part) => json({ ...part, cards: undefined });

  // The cells of a row: each with its element and the element holding its cards.
  const drawCell = (cell, data, cards, container) => {
    const box = container || R.el('div', { class: 'pi-cell__cards' });
    placeCards(box, cell.cards, data, cards);
    return { shell: shell(cell), node: R.cell(cell, data, box), box };
  };

  // A group of the backlog: a PI-Feature with its cards, or the tasks without one.
  const drawGroup = (group, data, cards) => {
    const empty = group.cards.length === 0;
    const box = R.backlogTasks(empty, data.texts);
    if (!empty) { placeCards(box, group.cards, data, cards); }
    return { feature: group.feature, empty, node: R.backlogGroup(group.feature, data, box), box };
  };

  const drawBacklog = (backlog, data, cards) => {
    const groups = backlog.groups.map((group) => drawGroup(group, data, cards));
    return { shell: backlogShell(backlog), node: R.backlog(backlog, data, groups.map((g) => g.node)), groups };
  };

  // Which groups the backlog has, in their order.
  const backlogShell = (backlog) => json([backlog.add_features, backlog.groups.map((group) => group.feature && group.feature.id)]);

  // Draws the whole grid; the elements of unchanged cards are reused.
  const mount = (root, data, cards) => {
    const nodes = [R.el('div', { class: 'pi-board__corner', text: data.texts.corner }),
                   ...data.columns.map((column) => R.columnHeader(column, data.texts)),
                   ...R.milestones(data)];
    const rows = data.rows.map((row) => {
      if (row.type === 'group') {
        const loads = row.loads.map((load, index) => ({ shell: json(load), node: R.teamLoad(row, data, index, load) }));
        nodes.push(R.groupHeader(row), ...loads.map((l) => l.node));
        return { loads };
      }
      const cells = row.cells.map((cell) => drawCell(cell, data, cards));
      nodes.push(R.rowHeader(row, data.texts), ...cells.map((c) => c.node));
      return { cells };
    });
    if (data.no_lanes) { nodes.push(R.el('p', { class: ['nodata', 'pi-board__no-lanes'], text: data.no_lanes })); }
    const backlog = drawBacklog(data.backlog, data, cards);
    nodes.push(backlog.node);
    root.style.setProperty('--pi-board-columns', data.columns.length);
    root.replaceChildren(...nodes);
    return { rows, backlog };
  };

  // Updates the grid in place: loads, cells and cards that changed.
  const patch = (data, cards, view) => {
    data.rows.forEach((row, r) => {
      const old = view.rows[r];
      if (row.type === 'group') {
        row.loads.forEach((load, index) => {
          const text = json(load);
          if (old.loads[index].shell === text) { return; }
          const node = R.teamLoad(row, data, index, load);
          old.loads[index].node.replaceWith(node);
          old.loads[index] = { shell: text, node };
        });
        return;
      }
      row.cells.forEach((cell, index) => {
        const known = old.cells[index];
        if (known.shell === shell(cell)) {
          placeCards(known.box, cell.cards, data, cards);
          return;
        }
        const drawn = drawCell(cell, data, cards, known.box);
        known.node.replaceWith(drawn.node);
        old.cells[index] = drawn;
      });
    });
    if (view.backlog.shell !== backlogShell(data.backlog)) {
      const drawn = drawBacklog(data.backlog, data, cards);
      view.backlog.node.replaceWith(drawn.node);
      view.backlog = drawn;
      return;
    }
    // A group is drawn anew when its feature changes or it gets or loses its last card (its note).
    data.backlog.groups.forEach((group, index) => {
      const known = view.backlog.groups[index];
      if (known.feature === group.feature && known.empty === (group.cards.length === 0)) {
        if (!known.empty) { placeCards(known.box, group.cards, data, cards); }
        return;
      }
      view.backlog.groups[index] = drawGroup(group, data, cards);
      known.node.replaceWith(view.backlog.groups[index].node);
    });
  };

  // Forgets the cards the board no longer shows, and takes their elements away.
  const forget = (data, cards) => {
    cards.forEach((known, id) => {
      if (!(id in data.cards)) { known.node.remove(); cards.delete(id); }
    });
  };

  // Shows the data on the board: the first time and after a change of the
  // layout by drawing the grid, otherwise by updating it.
  const show = (root, data) => {
    const cards = state ? state.cards : new Map();
    const layout = layoutKey(data);
    let view;
    if (state && state.layout === layout) {
      view = state.view;
      patch(data, cards, view);
    } else {
      view = mount(root, data, cards);
    }
    forget(data, cards);
    state = { data, cards, view, layout };
    root.dispatchEvent(new CustomEvent('pi-board:rendered', { bubbles: true, detail: { data } }));
  };

  // The board as the server sends it (PiBoardParts): named parts, each with a stamp of its content.
  let parts = {};
  let stamps = {};
  // What the server had seen of the plan with its last answer; it goes back with the next check.
  let seen = '';

  // The parts of a kind (their names start with it) by the id of what they show.
  const partsOf = (kind) => Object.fromEntries(
    Object.entries(parts).filter(([name]) => name.startsWith(kind)).map(([, part]) => [part.id, part]));

  // The data the board is drawn from, put together from its parts. A part the server did not send again is the same
  // object as before; whoever draws something of it compares that.
  const assemble = () => {
    const { frame, backlog, dependency_pairs, plan_check } = parts;
    const features = partsOf('feature-');
    const hidden = new Set(frame.hidden); // the cards a filter hides
    const seenOf = (ids) => ids.filter((id) => !hidden.has(id));
    const groups = backlog.features.map((id) => ({ feature: features[id], cards: seenOf(features[id].cards) }));
    if (backlog.others) { groups.push({ feature: null, cards: seenOf(backlog.others) }); }
    return { ...frame, hidden, cards: partsOf('card-'), features, rows: frame.rows.map((key) => parts[`row-${key}`]),
             backlog: { ...backlog, groups }, dependency_pairs, plan_check };
  };

  // Where the cards of the iterations are, by card id: { teamId, iterationId, column (its index), shown }; also those
  // a filter hides. Worked out when somebody asks for it, once per state of the board.
  const placesOf = (data) => {
    const places = new Map();
    Object.entries(parts).filter(([name, row]) => name.startsWith('row-') && row.cells).forEach(([, row]) => {
      const drawn = data.rows.includes(row);
      row.cells.forEach((cell, column) => cell.cards.forEach((id) => {
        places.set(id, { teamId: cell.team_id, iterationId: cell.iteration_id, column, shown: drawn && !data.hidden.has(id) });
      }));
    });
    return places;
  };

  // Takes over an answer of the server: the parts that differ from those shown (stamp null: a part that
  // is gone), or all of them when the page opens, and shows the board with them. The stamps count only
  // once the board shows their parts: after an error the server is told of none and sends all of them again.
  const take = (root, answer) => {
    if (state && !Object.keys(answer.stamps).length) { seen = answer.seen; return; }
    const now = { ...stamps, ...answer.stamps };
    stamps = {};
    seen = '';
    parts = { ...parts, ...answer.parts };
    Object.entries(answer.stamps).forEach(([name, stamp]) => {
      if (stamp === null) { delete parts[name]; delete now[name]; }
    });
    show(root, assemble());
    stamps = now;
    seen = answer.seen;
  };

  document.addEventListener('DOMContentLoaded', () => {
    const root = document.getElementById('pi-board');
    const source = document.getElementById('pi-board-data');
    if (!root || !source) { return; }
    // After Redmine's own page scripts, which wait for the same event and look at every element of the
    // page, for a field to focus and for tooltips. With a full board that takes a slow laptop more than a second.
    setTimeout(() => take(root, JSON.parse(source.textContent)));
  });

  window.PiBoard = Object.assign(window.PiBoard || {}, {
    grid: {
      // The data the board shows now, or null before it is drawn.
      data: () => (state ? state.data : null),
      // Where the cards of the iterations are (placesOf).
      places: () => (state.places ||= placesOf(state.data)),
      take: (answer) => take(document.getElementById('pi-board'), answer),
      // Puts every card where the data says: a dropped card was moved on the page before it was saved.
      redraw: () => show(document.getElementById('pi-board'), state.data),
      // The stamps of the parts shown, for the server to compare, and what it had seen when it sent them.
      shown: () => JSON.stringify(stamps),
      seen: () => seen,
      // The version of the board with these stamps in place of its own, null for a part that is gone (PiBoardParts.version).
      versionWith: (changed) => Object.values({ ...stamps, ...changed }).reduce((sum, stamp) => sum + (Number.parseInt(stamp, 36) || 0), 0)
    }
  });
})();
