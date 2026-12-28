// The board's own behaviour: dragging cards between cells (with their rank where the board has a
// rank field) and saving the move, after asking for a new assignee where the old one cannot follow
// the task into another team's project; the refresh, by polling, by what a websocket tells and for every other script
// (PiBoard.refresh), which waits while something is dragged or saved; the filter lists that apply
// themselves; the menus of the toolbar; the button that closes the message box.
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

  // While something is dragged or a change is being saved, the board is not refreshed, so
  // nobody loses what is in their hand: a refresh replaces the elements.
  function busy() {
    return dragged || window.PiBoard.saving() || document.querySelector('.pi-backlog__feature--dragging');
  }

  // However many changes are announced, the board leaves the server alone after an answer, for three times as long as
  // the answer took: a quick server is asked again almost at once, a busy one less often. Measured with 25 people
  // (developers.md, "Live updates"): longer only delays the changes, none at all makes everybody's saves wait. The open
  // boards hear of a change in the same moment (pi_board_live.js); the short random wait keeps them from asking in the
  // same moment too.
  const pause = (took) => Math.min(3 * took, 2000);
  const SPREAD = 250;
  let timer = null;
  let patience = null;
  let answered = 0;
  let earliest = 0;

  // Brings the grid up to the current state in Redmine, soon or now. Every script refreshes the
  // board through this (PiBoard.refresh).
  function refresh({ now = false } = {}) {
    if (now) { check(); return; }
    if (checking) { again = true; return; } // the pause counts from its answer
    timer ||= setTimeout(check, Math.max(Math.random() * SPREAD, earliest - Date.now()));
  }

  // One check at a time; a refresh asked for meanwhile, or while busy, runs when the check, the drag
  // or the save is over, and one for a page nobody sees when it is seen again. An answer to a check
  // started before a change of this board was saved may show the board without it, so it is dropped
  // and the board asked again.
  let checking = false;
  let again = false;

  function askNoMore() {
    clearTimeout(timer);
    clearTimeout(patience);
    timer = null;
    patience = null;
  }

  // Asks the server for what differs from the board shown (pi_board_grid.js takes it over), and shows
  // when the board was last checked.
  function check() {
    askNoMore();
    const root = board();
    if (!root || !root.dataset.gridUrl) { return; }
    if (checking || busy() || document.hidden) { again = true; return; }
    putBack();
    checking = true;
    again = false;
    const asked = Date.now();
    const started = window.PiBoard.saves();
    const url = new URL(root.dataset.gridUrl, window.location.href);
    url.searchParams.set('seen', window.PiBoard.grid.seen());
    window.PiBoard.http.send('POST', url, window.PiBoard.grid.shown(), '').then((answer) => {
      showUpdated();
      if (!answer) { return; }
      if (answer.reload) { reload(); return; }
      // An answer that came during a drag or from before a move is dropped, and the board asked again.
      if (busy() || started !== window.PiBoard.saves()) { again = true; return; }
      window.PiBoard.grid.take(answer);
    }).catch(() => { /* the server did not answer: the next check asks again */ }).finally(() => {
      checking = false;
      answered = Date.now();
      earliest = answered + pause(answered - asked);
      if (again) { again = false; refresh(); }
      takeOverSoon();
    });
  }

  // The plugin was updated since the page was opened. What is typed in a dialog or in the form of a card would be lost,
  // so until it is closed or saved the page stays: the next check is told the same.
  function reload() {
    const typed = !document.getElementById('pi-side-tab-task')?.hidden &&
      [...document.querySelectorAll('#pi-board-card-panel [data-original]')].some((field) => field.value !== field.dataset.original);
    if (!typed && !busy() && !document.querySelector('dialog[open]')) { window.location.reload(); }
  }

  // The viewer's local time, as the server does not know the browser's zone.
  function showUpdated() {
    const updated = document.querySelector('.pi-board-updated time');
    if (updated) { updated.textContent = new Date().toLocaleTimeString(); }
  }

  // The board asks at the interval of the settings. While a websocket tells it of every change (pi_board_live.js), it
  // asks by itself at most every RARELY: for what no message tells of, such as a changed capacity.
  const RARELY = 15000;
  let told = false;
  function startPolling() {
    showUpdated();
    const root = board();
    const seconds = root ? Number.parseInt(root.dataset.refreshInterval, 10) : 0;
    if (seconds > 0) {
      setInterval(() => { if (!told || Date.now() - answered > RARELY) { refresh(); } }, seconds * 1000);
    }
  }

  // What a websocket tells of a change: that there is one, or an answer with the parts that changed. The board takes them
  // over once nothing is dragged or being saved and its own last change is in them. The version of the answer tells
  // whether the board shows everything then: if not, it missed something and asks. What comes while it is drawn is taken over
  // together, after a pause that follows the time that took: a slow computer draws longer than the server needs for a change.
  const messages = [];
  let sent = false; // whether the last message brought what changed
  let rested = 0;
  let taking = null;

  function hear(message) {
    messages.push(message);
    sent = Boolean(message.answer);
    takeOverSoon();
  }

  function takeOverSoon() {
    taking ||= setTimeout(takeOver, Math.max(0, rested - Date.now()));
  }

  function takeOver() {
    taking = null;
    if (!messages.length || checking || busy()) { return; } // when that is over
    const { grid } = window.PiBoard;
    const news = { seen: grid.seen(), stamps: {}, parts: {} };
    const answers = messages.map(({ answer }) => answer && JSON.parse(answer));
    answers.filter((answer) => answer && later(answer.seen, news.seen)).forEach((answer) => {
      Object.assign(news.stamps, answer.stamps);
      Object.assign(news.parts, answer.parts);
      Object.assign(news, { seen: answer.seen, version: answer.version });
    });
    if (answers.every(Boolean) && !contains(news.seen)) { return; } // its own change is in the next one
    messages.length = 0;
    const complete = answers.every(Boolean) && (news.version === undefined || news.version === grid.versionWith(news.stamps));
    if (!complete || document.hidden) { refresh(); return; }
    askNoMore();
    const started = Date.now();
    grid.take(news);
    showUpdated();
    answered = Date.now();
    rested = answered + pause(answered - started);
  }

  // What the server had seen of the plan (PiBoardState::State#seen): the last number in the change log, how many of the
  // numbers before it were there, since one may appear late, and when it had compared the board with Redmine.
  const seenOf = (seen) => seen.split('-').map(Number);
  function later(seen, than) {
    const before = seenOf(than);
    const newer = seenOf(seen).map((number, i) => number - before[i]);
    return newer.find((difference) => difference) > 0;
  }

  // Whether the last change saved here is in it.
  function contains(seen) { return seenOf(seen)[0] >= window.PiBoard.http.saved(); }

  // After a change of this board was saved: the next message brings it with everything that follows from it. Without one
  // within PATIENCE, or if messages do not bring this board what changed, it asks.
  const PATIENCE = 2000;
  function settle() {
    putBack();
    if (!sent || contains(window.PiBoard.grid.seen())) { refresh(); return; }
    patience ||= setTimeout(refresh, PATIENCE);
    takeOverSoon();
  }

  // Whether a websocket tells of every change from now on. What changed before it was there, nobody told.
  function listen(on) {
    told = on;
    sent = false;
    messages.length = 0;
    refresh();
  }

  // A card whose move was refused goes back to where it is in Redmine, once no other one is on its way.
  let refused = false;
  function putBack() {
    if (!refused || busy()) { return; }
    refused = false;
    window.PiBoard.grid.redraw();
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
      refused = true;
      putBack();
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

  window.PiBoard = Object.assign(window.PiBoard || {}, { refresh, settle, listen, hear });

  document.addEventListener('DOMContentLoaded', startPolling);
  document.addEventListener('visibilitychange', () => { if (!document.hidden && again) { refresh({ now: true }); } });

  document.addEventListener('click', (e) => {
    if (e.target.closest && e.target.closest('.pi-board-refresh')) { refresh({ now: true }); }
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

  // A refresh put off during a drag runs when it ends. On window, so that it runs after the dragend
  // handlers on document have let go of what was dragged.
  window.addEventListener('dragend', () => {
    if (again) { refresh(); }
    takeOverSoon();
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
