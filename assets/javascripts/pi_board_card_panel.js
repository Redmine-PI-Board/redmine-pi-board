// The side panel of a card: opened by a click on the card, it saves
// only the fields the user changed, through the board's write path.
(() => {
  'use strict';

  let busy = false;
  let current = null; // the URL of the card's form in the Task tab

  const dialog = () => document.getElementById('pi-board-card-panel');
  const content = () => dialog().querySelector('.pi-card-panel-content');
  const panel = () => content().querySelector('.pi-card-panel');

  // kind: 'error' (red, announced at once), 'warning' (a hint) or 'notice' (done), Redmine's flash styles.
  const message = (text, kind = 'error') => {
    const box = content().querySelector('.pi-card-panel__message');
    if (!box) { return; }
    box.classList.remove('error', 'warning', 'notice');
    box.classList.add(kind);
    box.setAttribute('role', kind === 'error' ? 'alert' : 'status');
    box.textContent = text;
    box.hidden = false;
  };

  // What the form showed on opening, so that only changed fields are saved.
  const rememberOriginals = () => {
    const form = content().querySelector('.pi-card-panel__form');
    if (!form) { return; }
    [...form.elements].forEach((field) => { if (field.name) { field.dataset.original = field.value; } });
  };

  // Resolves with whether the form was shown: an answer for a card the user has left meanwhile (a slow
  // one, for a card clicked before) is dropped, also when it is a refusal.
  const load = (url) => window.PiBoard.http.html(url, dialog().dataset.error).then((html) => {
    if (url !== current) { return false; }
    content().innerHTML = html;
    rememberOriginals();
    return true;
  }).catch((error) => {
    if (url !== current) { return false; }
    window.PiBoard.side?.hideTask();
    const box = document.querySelector('.pi-board-message');
    if (box) { box.textContent = error.message; box.hidden = false; }
    return false;
  });

  // The tab answers the click at once; the form follows when the server sends it.
  const open = (url) => {
    current = url;
    content().textContent = dialog().dataset.loading || '';
    window.PiBoard.side?.showTask();
    return load(url);
  };

  // Only what the user changed is sent; the iteration and the team go along as chosen.
  const changedFields = (form) => {
    const body = new URLSearchParams();
    [...form.elements].forEach((field) => {
      if (!field.name || field.disabled || field.readOnly) { return; }
      const original = field.dataset.original;
      if (original !== undefined && original === field.value) { return; }
      body.set(field.name, field.value);
    });
    return body;
  };

  const submit = (form) => {
    if (busy) { return; }
    const body = changedFields(form);
    if ([...body.keys()].length === 0) { message(dialog().dataset.unchanged || '', 'warning'); return; }
    body.set('lock_version', panel().dataset.lockVersion);
    busy = true;
    window.PiBoard.http.send('PATCH', panel().dataset.editUrl, body, dialog().dataset.error).then(() => {
      // The form stays open with the saved values and the new lock version, and says that it saved.
      document.querySelector('.pi-board-refresh')?.click();
      return load(current).then((shown) => { if (shown) { message(dialog().dataset.saved || '', 'notice'); } });
    }).catch((error) => message(error.message)).finally(() => { busy = false; });
  };

  // A click on the card itself opens the panel: not on a link, a button or a field on it, and not
  // when the card was dragged.
  document.addEventListener('click', (e) => {
    if (!e.target.closest || !dialog()) { return; }
    if (e.target.closest('.pi-card-panel__close')) { window.PiBoard.side?.hideTask(); return; }
    const card = e.target.closest('.pi-card');
    if (!card || e.target.closest('a, button, input, select, textarea')) { return; }
    if (card.dataset.panelUrl) { open(card.dataset.panelUrl); }
  });

  // Enter on a focused card opens the panel too, the way to move a card without a mouse
  // (pi_board_lines.js selects its lines on the same key). Not on a control inside the card.
  document.addEventListener('keydown', (e) => {
    if (e.key !== 'Enter' || !dialog() || !e.target.matches?.('.pi-card[data-panel-url]')) { return; }
    open(e.target.dataset.panelUrl);
  });

  document.addEventListener('submit', (e) => {
    if (e.target.matches?.('.pi-card-panel__form')) { e.preventDefault(); submit(e.target); }
  });
})();
