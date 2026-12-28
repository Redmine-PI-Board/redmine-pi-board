// The board's own behaviour: dragging cards between cells (with their rank where the board has a
// rank field) and saving the move, after asking for a new assignee where the old one cannot follow
// the task into another team's project; the filter lists that apply themselves; the menus of the
// toolbar; the button that closes the message box.
(() => {
  'use strict';
  let dragged = null;

  function board() { return document.getElementById('pi-board'); }

  function rankable() { return board() && board().dataset.rankable === 'true'; }

  // A cell of the grid or the PI backlog, if it takes drops.
  // A collapsed iteration (pi_board_layout.js) shows no cards and takes none.
  function dropTarget(element) {
    const cell = element.closest && element.closest('.pi-cell:not(.pi-col--collapsed), .pi-backlog');
    return cell && cell.dataset.dropTarget === 'true' ? cell : null;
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

  // position: undefined without a rank field, otherwise { after: card element
  // the dragged card was put before, or null for the end of the cell }.
  function persist(card, cell, position) {
    const { teamId, iterationId, assigneeId, backlog } = cell.dataset;
    const to = backlog ? { iteration_id: '' } : { iteration_id: iterationId, team_id: teamId };
    if (assigneeId !== undefined) { to.assignee_id = assigneeId; }
    const key = `task-${card.dataset.issueId}`;
    card.classList.add('pi-card--saving');
    window.PiBoard.save(key, () => move(card, to, position)).catch((error) => {
      window.PiBoard.putBack();
      if (error.message) { window.PiBoard.http.boardMessage(error.message, key); }
    }).finally(() => {
      if (!window.PiBoard.saving(key)) { card.classList.remove('pi-card--saving'); }
    });
  }

  // Redmine may ask for another assignee; the move counts as being saved meanwhile.
  function move(card, to, position) {
    const body = new URLSearchParams({ ...to, pi: board().dataset.pi, lock_version: card.dataset.lockVersion });
    if (position) { body.set('after_id', position.after ? position.after.dataset.issueId : ''); }
    return window.PiBoard.http.send('PATCH', card.dataset.moveUrl, body, board().dataset.moveError).catch((error) => {
      if (!error.data?.assignees) { throw error; }
      return askAssignee(error).then((assignee) => move(card, { ...to, assignee_id: assignee }, position));
    });
  }

  // The task was dropped on a team (a subproject) in which its assignee cannot be assigned: the
  // user picks someone who can, or nobody, and the move is sent again with that assignee; on
  // Cancel or Escape the card goes back to its place (rejected without a message).
  function askAssignee(error) {
    const dialog = document.getElementById('pi-board-assignee');
    const select = dialog.querySelector('select');
    const { el } = window.PiBoard.render;
    dialog.querySelector('#pi-assignee-message').textContent = error.message;
    select.replaceChildren(el('option', { attrs: { value: '' }, text: select.dataset.none }),
      ...error.data.assignees.map((person) => el('option', { attrs: { value: person.id }, text: person.name })));
    dialog.returnValue = '';
    dialog.showModal();
    select.focus();
    return new Promise((resolve, reject) => {
      dialog.addEventListener('close', () => {
        if (dialog.returnValue === 'move') { resolve(select.value); } else { reject(new Error('')); }
      }, { once: true });
    });
  }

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
    card.classList.add('pi-card--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', card.dataset.issueId);
  });

  document.addEventListener('dragend', () => {
    if (dragged) { dragged.classList.remove('pi-card--dragging'); }
    dragged = null;
    clearDropMarks();
    document.querySelectorAll('.pi-cell--over').forEach((c) => {
      c.classList.remove('pi-cell--over');
    });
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
    const backlog = !!cell.dataset.backlog;
    // On the backlog the card is not moved here: the refresh puts it under its feature.
    if (backlog && card.closest('.pi-backlog')) { return; }
    const container = backlog ? null : cell.querySelector('.pi-cell__cards');
    const next = container && rankable() ? cardAfter(container, e.clientX, e.clientY) : null;
    // Dropped where it already is (or into its own cell without ranks): nothing to save.
    const unchanged = next === card.nextElementSibling || (!next && !card.nextElementSibling);
    if (!backlog && cell === card.closest('.pi-cell') && (!rankable() || unchanged)) { return; }
    if (container) { container.insertBefore(card, next); }
    persist(card, cell, container && rankable() ? { after: next } : undefined);
  });
})();
