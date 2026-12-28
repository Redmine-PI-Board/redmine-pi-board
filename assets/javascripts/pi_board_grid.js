// The grid of the board, drawn in the browser from the data the server
// sends (PiBoardData): first from the page, after a change from the board's
// refresh (pi_board.js). An update only touches what changed: a card whose data
// is the same keeps its element, cards move between cells as elements, and only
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
    data.people, data.editable, data.texts, data.columns, data.milestones, data.no_lanes, Boolean(data.backlog),
    data.rows.map((row) => [row.type, row.key, row.name, row.absence])
  ]);

  // The element of a card: the one it has if its data is unchanged, otherwise a new one.
  const cardNode = (data, id, cards) => {
    const value = data.cards[id];
    const text = json(value);
    const known = cards.get(id);
    if (known && known.text === text) { return known.node; }
    const node = R.card(value, data);
    cards.set(id, { text, node });
    return node;
  };

  // Puts the cards in the container in the given order, moving only those that
  // are not in place yet. Elements left at the end belong elsewhere or to no card
  // any more: those of other cells are put into their cell when it is reached.
  const placeCards = (container, ids, data, cards) => {
    ids.forEach((id, index) => {
      const node = cardNode(data, id, cards);
      const current = container.children[index];
      if (current !== node) { container.insertBefore(node, current || null); }
    });
    while (container.children.length > ids.length) { container.lastElementChild.remove(); }
  };

  const shell = (part) => json({ ...part, cards: undefined });

  // The cells of a row: each with its element and the element holding its cards.
  const drawCell = (cell, data, cards, container) => {
    const box = container || R.el('div', { class: 'pi-cell__cards' });
    placeCards(box, cell.cards, data, cards);
    return { shell: shell(cell), node: R.cell(cell, data, box), box };
  };

  const drawBacklog = (backlog, data, cards) => {
    const groups = backlog.groups.map((group) => {
      const box = R.backlogTasks(group, data.texts);
      if (group.cards.length) { placeCards(box, group.cards, data, cards); }
      return { node: R.backlogGroup(group, data.texts, box), box };
    });
    return { shell: backlogShell(backlog), node: R.backlog(backlog, data, groups.map((g) => g.node)), groups };
  };

  // A backlog is drawn anew when its features change or a group gets or loses
  // its last card (its note); otherwise only its cards are put in place.
  const backlogShell = (backlog) =>
    json([backlog.add_features, backlog.groups.map((group) => [group.feature, group.cards.length === 0])]);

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
    const backlog = data.backlog ? drawBacklog(data.backlog, data, cards) : null;
    if (backlog) { nodes.push(backlog.node); }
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
    if (!data.backlog) { return; }
    if (view.backlog.shell !== backlogShell(data.backlog)) {
      const drawn = drawBacklog(data.backlog, data, cards);
      view.backlog.node.replaceWith(drawn.node);
      view.backlog = drawn;
      return;
    }
    data.backlog.groups.forEach((group, index) => {
      if (group.cards.length) { placeCards(view.backlog.groups[index].box, group.cards, data, cards); }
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
    root.dataset.version = data.version;
    root.dispatchEvent(new CustomEvent('pi-board:rendered', { bubbles: true, detail: { data } }));
  };

  document.addEventListener('DOMContentLoaded', () => {
    const root = document.getElementById('pi-board');
    const source = document.getElementById('pi-board-data');
    if (!root || !source) { return; }
    // After Redmine's own page scripts, which wait for the same event and look at every element of the
    // page, for a field to focus and for tooltips. With a full board that takes a slow laptop more than a second.
    setTimeout(() => show(root, JSON.parse(source.textContent)));
  });

  // The data the board shows with the parts that changed since: cards
  // (null: gone from the board), cells and team loads by row key and column,
  // and the backlog, dependency lines and panels when they changed.
  const merge = (answer) => {
    const { delta } = answer;
    const data = { ...state.data, version: answer.version, cards: { ...state.data.cards } };
    Object.entries(delta.cards || {}).forEach(([id, card]) => {
      if (card) { data.cards[id] = card; } else { delete data.cards[id]; }
    });
    const rows = data.rows.map((row) => ({ ...row }));
    const byKey = new Map(rows.map((row) => [row.key, row]));
    const put = (changes, field) => (changes || []).forEach(([key, col, value]) => {
      const row = byKey.get(key);
      if (!row) { return; }
      row[field] = row[field].slice();
      row[field][col] = value;
    });
    put(delta.cells, 'cells');
    put(delta.loads, 'loads');
    data.rows = rows;
    ['backlog', 'dependency_pairs', 'panels'].forEach((part) => {
      if (part in delta) { data[part] = delta[part]; }
    });
    return data;
  };

  window.PiBoard = Object.assign(window.PiBoard || {}, {
    grid: {
      // The data the board shows now, or null before it is drawn.
      data: () => (state ? state.data : null),
      show: (data) => show(document.getElementById('pi-board'), data),
      // Puts every card where the data says: a dropped card was moved on the page before it was saved.
      redraw: () => show(document.getElementById('pi-board'), state.data),
      merge
    }
  });
})();
