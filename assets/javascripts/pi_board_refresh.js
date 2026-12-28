// Keeps the board current: by polling, by what a websocket tells (pi_board_live.js) and for every other script
// (PiBoard.refresh). It waits while something is dragged or saved, and while nobody sees the page.
(() => {
  'use strict';

  function board() { return document.getElementById('pi-board'); }

  // While something is dragged or a change is being saved, the board is not refreshed, so
  // nobody loses what is in their hand: a refresh replaces the elements.
  function busy() {
    return window.PiBoard.saving() || document.querySelector('.pi-card--dragging, .pi-backlog__feature--dragging');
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
    redrawRefused();
    checking = true;
    again = false;
    const asked = Date.now();
    const started = window.PiBoard.saves();
    const url = new URL(root.dataset.gridUrl, window.location.href);
    url.searchParams.set('seen', window.PiBoard.grid.seen());
    window.PiBoard.http.send('POST', url, window.PiBoard.grid.shown(), '').then((answer) => {
      showUpdated();
      if (lost) { window.PiBoard.reconnect?.(); }
      lost = 0;
      // An answer that came during a drag or from before a move is dropped, and the board asked again. The notice stays
      // until then, too: without it the board would move under what is dragged.
      if (busy() || started !== window.PiBoard.saves()) { again = true; return; }
      window.PiBoard.http.connection('');
      if (!answer) { return; }
      if (answer.reload) { reload(); return; }
      window.PiBoard.grid.take(answer);
    }, (error) => failed(error, asked)).finally(() => {
      checking = false;
      answered = Date.now();
      earliest = answered + pause(answered - asked);
      if (again) { again = false; refresh(); }
      takeOverSoon();
    });
  }

  // Since when no check was answered, 0 while they are. Until one is, the board asks again by itself, whatever its
  // interval. A laptop that wakes up has no network for a moment, so it says so only if that takes longer.
  const RETRY = 5000;
  let lost = 0;

  function failed({ status }, asked) {
    lost ||= asked;
    timer ||= setTimeout(check, RETRY);
    if (busy() || status === 401) { return; } // the notice must not move the board now, or says it already
    if (status === 403 || status === 404) {
      window.PiBoard.http.connection('gone');
    } else if (Date.now() - lost >= RETRY) {
      window.PiBoard.http.connection('unreachable');
    }
  }

  // The plugin was updated since the page was opened, or someone else signed in. What is typed in a dialog or in the form
  // of a card would be lost, so until it is closed or saved the page stays: the next check is told the same.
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
    if (!complete || lost || document.hidden) { refresh(); return; }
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
    redrawRefused();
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
    refused = true;
    redrawRefused();
  }

  function redrawRefused() {
    if (!refused || busy()) { return; }
    refused = false;
    window.PiBoard.grid.redraw();
  }

  window.PiBoard = Object.assign(window.PiBoard || {}, { refresh, settle, listen, hear, putBack });

  document.addEventListener('DOMContentLoaded', startPolling);
  // Seen again, the board asks at once: its timers were slow or stood still, and its user may have signed in again in
  // another tab, so that a change would be sent with an old token.
  document.addEventListener('visibilitychange', () => { if (!document.hidden) { refresh({ now: true }); } });

  document.addEventListener('click', (e) => {
    if (e.target.closest && e.target.closest('.pi-board-refresh')) { refresh({ now: true }); }
  });

  // A refresh put off during a drag runs when it ends. On window, so that it runs after the dragend
  // handlers on document have let go of what was dragged.
  window.addEventListener('dragend', () => {
    if (again) { refresh(); }
    takeOverSoon();
  });
})();
