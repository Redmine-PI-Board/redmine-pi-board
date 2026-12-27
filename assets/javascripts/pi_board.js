// The board's own behaviour: dragging cards between cells (with their rank where the board has a
// rank field) and saving the move, after asking for a new assignee where the old one cannot follow
// the task into another team's project; the refresh, by polling and for every other script
// (PiBoard.refresh), which waits while something is dragged or saved; the filter lists that apply
// themselves; the menus of the toolbar; the button that closes the message box.
(() => {
  'use strict';
  let dragged = null;
  let origin = null;

  function board() { return document.getElementById('pi-board'); }

  function rankable() { return board() && board().dataset.rankable === 'true'; }

  // A cell of the grid or the PI backlog, if it takes drops.
  // A collapsed iteration (pi_board_layout.js) shows no cards and takes none.
  function dropTarget(element) {
    const cell = element.closest && element.closest('.pi-cell:not(.pi-col--collapsed), .pi-backlog');
    return cell && cell.dataset.dropTarget === 'true' ? cell : null;
  }

  function revert(card, from) {
    if (from.next && from.next.parentNode === from.parent) {
      from.parent.insertBefore(card, from.next);
    } else {
      from.parent.appendChild(card);
    }
  }

  // The card of the cell the dragged card would be put before at this point, or null
  // to put it at the end. Cards fill a wide cell row by row, two or more side by side:
  // there the half of a card the pointer is in counts, in a narrow cell its height.
  function cardAfter(container, x, y) {
    const cards = Array.prototype.filter.call(container.querySelectorAll('.pi-card'), (c) => {
      return c !== dragged;
    });
    const sideBySide = window.getComputedStyle(container).gridTemplateColumns.trim().split(/\s+/).length > 1;
    for (let i = 0; i < cards.length; i += 1) {
      const box = cards[i].getBoundingClientRect();
      if (y < box.top) { return cards[i]; }
      const before = sideBySide ? x < box.left + box.width / 2 : y < box.top + box.height / 2;
      if (y < box.bottom && before) { return cards[i]; }
    }
    return null;
  }

  function clearDropMarks() {
    document.querySelectorAll('.pi-card--drop-before').forEach((c) => {
      c.classList.remove('pi-card--drop-before');
    });
  }

  // While a card or a PI-Feature of the backlog is dragged or saved, the board is not refreshed, so
  // nobody loses what is in their hand: a refresh replaces the elements.
  function busy() {
    return dragged || document.querySelector('.pi-card--saving, .pi-backlog__feature--dragging, .pi-backlog__feature--saving');
  }

  // One check at a time; a refresh asked for meanwhile, or while busy, runs when the check, the drag
  // or the save is over. generation counts the changes made on this board: an answer to a check
  // started before a change shows the board without it, so it is dropped and the board asked again.
  let checking = false;
  let again = false;
  let generation = 0;

  // Brings the grid up to the current state in Redmine if it changed (the server sends the board as
  // data, pi_board_grid.js updates what changed), and shows when the board was last checked. Every
  // script refreshes the board through this (PiBoard.refresh); after a change of its own it passes
  // { changed: true }.
  function refresh({ changed = false } = {}) {
    if (changed) { generation += 1; }
    const root = board();
    if (!root || !root.dataset.gridUrl) { return; }
    if (checking || busy()) { again = true; return; }
    checking = true;
    again = false;
    const started = generation;
    const url = new URL(root.dataset.gridUrl, window.location.href);
    url.searchParams.set('version', root.dataset.version || '');
    fetch(url, {
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' }
    }).then((response) => {
      if (!response.ok) { return; }
      showUpdated();
      if (response.status === 204) { return; }
      return response.json().then((answer) => {
        // An answer that came during a drag or from before a move is dropped, and the board asked again.
        if (busy() || started !== generation) { again = true; return; }
        // The parts that changed since the version shown, or the whole board.
        window.PiBoard.grid.show(answer.delta ? window.PiBoard.grid.merge(answer) : answer);
      });
    }).catch(() => {}).finally(() => {
      checking = false;
      if (again) { again = false; refresh(); }
    });
  }

  // The viewer's local time, as the server does not know the browser's zone.
  function showUpdated() {
    const updated = document.querySelector('.pi-board-updated time');
    if (updated) { updated.textContent = new Date().toLocaleTimeString(); }
  }

  function startPolling() {
    showUpdated();
    const root = board();
    const seconds = root ? Number.parseInt(root.dataset.refreshInterval, 10) : 0;
    if (seconds > 0) {
      setInterval(() => { if (!document.hidden) { refresh(); } }, seconds * 1000);
    }
  }

  // position: undefined without a rank field, otherwise { after: card element
  // the dragged card was put before, or null for the end of the cell }.
  function persist(card, cell, from, position) {
    const body = new URLSearchParams();
    body.set('pi', board().dataset.pi);
    if (cell.dataset.backlog) {
      body.set('iteration_id', ''); // the team and the assignee stay
    } else {
      body.set('team_id', cell.dataset.teamId);
      body.set('iteration_id', cell.dataset.iterationId);
    }
    if (cell.dataset.assigneeId !== undefined) { body.set('assignee_id', cell.dataset.assigneeId); }
    body.set('lock_version', card.dataset.lockVersion);
    if (position) { body.set('after_id', position.after ? position.after.dataset.issueId : ''); }
    save(card, from, body);
  }

  // While the question is open the card stays where it was dropped and counts as saved, so no
  // refresh replaces it.
  function save(card, from, body) {
    card.classList.add('pi-card--saving');
    let asking = false;
    window.PiBoard.http.send('PATCH', card.dataset.moveUrl, body, board().dataset.moveError).then(() => {
      window.PiBoard.http.hideBoardMessage();
    }).catch((error) => {
      if (error.data.assignees) {
        asking = true;
        askAssignee(error, card, from, body);
        return;
      }
      revert(card, from);
      window.PiBoard.http.boardMessage(error.message);
    }).finally(() => {
      if (asking) { return; }
      card.classList.remove('pi-card--saving');
      // The new loads, ranks and lock versions, and after a conflict the other change.
      refresh({ changed: true });
    });
  }

  // The task was dropped on a team (a subproject) in which its assignee cannot be assigned: the
  // user picks someone who can, or nobody, and the move is sent again with that assignee; on
  // Cancel or Escape the card goes back to its place.
  function askAssignee(error, card, from, body) {
    const dialog = document.getElementById('pi-board-assignee');
    const select = dialog.querySelector('select');
    const { el } = window.PiBoard.render;
    dialog.querySelector('#pi-assignee-message').textContent = error.message;
    select.replaceChildren(el('option', { attrs: { value: '' }, text: select.dataset.none }),
      ...error.data.assignees.map((person) => el('option', { attrs: { value: person.id }, text: person.name })));
    dialog.returnValue = '';
    dialog.addEventListener('close', () => {
      if (dialog.returnValue === 'move') {
        body.set('assignee_id', select.value);
        save(card, from, body);
        return;
      }
      revert(card, from);
      card.classList.remove('pi-card--saving');
      refresh();
    }, { once: true });
    dialog.showModal();
    select.focus();
  }

  window.PiBoard = Object.assign(window.PiBoard || {}, { refresh });

  document.addEventListener('DOMContentLoaded', startPolling);

  document.addEventListener('click', (e) => {
    if (e.target.closest && e.target.closest('.pi-board-refresh')) { refresh(); }
  });

  document.addEventListener('change', (e) => {
    if (e.target.matches && e.target.matches('[data-pi-board-autosubmit]')) {
      e.target.form.submit();
    }
  });

  // The menus of the toolbar: "All" and "None" tick the boxes of their own menu; a menu closes on
  // Escape and on a click outside it. The message box closes with its button.
  const openMenus = () => document.querySelectorAll('details.pi-menu[open]');
  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const tick = e.target.closest('[data-pi-menu-tick]');
    if (tick) {
      tick.closest('.pi-menu').querySelectorAll('input[type=checkbox]').forEach((box) => {
        box.checked = tick.dataset.piMenuTick === 'all';
      });
    }
    openMenus().forEach((menu) => { if (!menu.contains(e.target)) { menu.open = false; } });
    if (e.target.closest('.pi-board-message__close')) { window.PiBoard.http.hideBoardMessage(); }
  });
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Escape') { return; }
    openMenus().forEach((menu) => {
      menu.open = false;
      if (menu.contains(document.activeElement)) { menu.querySelector('summary').focus(); }
    });
  });

  document.addEventListener('dragstart', (e) => {
    const card = e.target.closest && e.target.closest('.pi-card[data-move-url]');
    if (!card) { return; }
    dragged = card;
    origin = { cell: card.closest('.pi-cell'), parent: card.parentNode, next: card.nextSibling };
    card.classList.add('pi-card--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', card.dataset.issueId);
  });

  document.addEventListener('dragend', () => {
    if (dragged) { dragged.classList.remove('pi-card--dragging'); }
    dragged = null;
    origin = null;
    clearDropMarks();
    document.querySelectorAll('.pi-cell--over').forEach((c) => {
      c.classList.remove('pi-cell--over');
    });
  });

  // A refresh put off during a drag runs when it ends. On window, so that it runs after the dragend
  // handlers on document have let go of what was dragged.
  window.addEventListener('dragend', () => {
    if (again) { refresh(); }
  });

  document.addEventListener('dragover', (e) => {
    const cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.add('pi-cell--over');
    if (rankable() && !cell.dataset.backlog) {
      clearDropMarks();
      const next = cardAfter(cell.querySelector('.pi-cell__cards'), e.clientX, e.clientY);
      if (next) { next.classList.add('pi-card--drop-before'); }
    }
  });

  document.addEventListener('dragleave', (e) => {
    const cell = dropTarget(e.target);
    if (cell && !cell.contains(e.relatedTarget)) {
      cell.classList.remove('pi-cell--over');
      clearDropMarks();
    }
  });

  document.addEventListener('drop', (e) => {
    const cell = dragged && dropTarget(e.target);
    if (!cell) { return; }
    e.preventDefault();
    cell.classList.remove('pi-cell--over');
    clearDropMarks();
    const card = dragged;
    const from = origin;
    const backlog = !!cell.dataset.backlog;
    // On the backlog the card is not moved here: the refresh puts it under its feature.
    if (backlog && card.closest('.pi-backlog')) { return; }
    const container = backlog ? null : cell.querySelector('.pi-cell__cards');
    const next = container && rankable() ? cardAfter(container, e.clientX, e.clientY) : null;
    // Dropped where it already is (or into its own cell without ranks): nothing to save.
    const unchanged = next === card.nextElementSibling || (!next && !card.nextElementSibling);
    if (!backlog && cell === from.cell && (!rankable() || unchanged)) { return; }
    if (container) { container.insertBefore(card, next); }
    persist(card, cell, from, container && rankable() ? { after: next } : undefined);
  });
})();
