// The proposals of the plan check (PB-804): a button opens a dialog with a proposed
// move per task, ticked; "Apply" saves the ticked moves through the board's write
// path (the same checks as a drop, with the lock version each proposal was made
// with), shows per row what was saved or why not, and refreshes the board.
(() => {
  'use strict';

  let busy = false;

  const http = () => window.PiBoard.http;
  const dialog = () => document.getElementById('pi-board-proposals');
  const content = () => dialog().querySelector('.pi-proposals-content');
  const refreshBoard = () => document.querySelector('.pi-board-refresh')?.click();

  const open = (url) => http().html(url, dialog().dataset.error).then((html) => {
    content().innerHTML = html;
    if (!dialog().open) { dialog().showModal(); }
    (content().querySelector('.pi-proposals__tick, .pi-proposals__apply') || dialog().querySelector('.pi-proposals-close')).focus();
  }).catch((error) => http().showMessage(document.querySelector('.pi-board-message'), error.message));

  const showResults = (form, results, count) => {
    let saved = 0;
    results.forEach((result) => {
      const box = form.querySelector(`.pi-proposals__tick[data-id="${result.id}"]`);
      const cell = box?.closest('tr').querySelector('.pi-proposals__result');
      if (!cell) { return; }
      const ok = result.errors.length === 0;
      if (ok) {
        saved += 1;
        box.checked = false;
        box.disabled = true;
      }
      cell.textContent = ok ? dialog().dataset.saved : result.errors.join(' ');
      cell.classList.toggle('pi-proposals__result--failed', !ok);
    });
    form.querySelector('.pi-proposals__summary').textContent =
      dialog().dataset.applied.replace('__SAVED__', saved).replace('__COUNT__', count);
  };

  const apply = (form) => {
    const message = form.querySelector('.pi-proposals__message');
    const ticked = [...form.querySelectorAll('.pi-proposals__tick:checked:not(:disabled)')];
    message.hidden = true;
    if (busy) { return; }
    if (ticked.length === 0) {
      http().showMessage(message, dialog().dataset.noneTicked);
      return;
    }
    // One entry per move, each starting with its id (Rails reads moves[] as a list of hashes).
    const body = new URLSearchParams();
    ticked.forEach((box) => {
      body.append('moves[][id]', box.dataset.id);
      body.append('moves[][iteration_id]', box.dataset.iterationId);
      body.append('moves[][lock_version]', box.dataset.lockVersion);
      if (box.dataset.assigneeId !== undefined) { body.append('moves[][assignee_id]', box.dataset.assigneeId); }
    });
    busy = true;
    http().send('POST', form.closest('.pi-proposals').dataset.movesUrl, body, dialog().dataset.error)
      .then((data) => {
        showResults(form, data.results, ticked.length);
        refreshBoard();
      })
      .catch((error) => http().showMessage(message, error.message))
      .finally(() => { busy = false; });
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest || !dialog()) { return; }
    const button = e.target.closest('.pi-proposals-open');
    if (button) { open(button.dataset.url); return; }
    if (e.target.closest('.pi-proposals-close')) { dialog().close(); }
  });

  document.addEventListener('submit', (e) => {
    if (e.target.matches?.('.pi-proposals__form')) {
      e.preventDefault();
      apply(e.target);
    }
  });
})();
