// "Carry over" on a card of an ended iteration: one action, through the board's write path,
// either moves the task to the next iteration or, with the setting "Carry-over mode", creates a
// follow-up task there and closes the task (asked for first). Then the board refreshes, so the
// card, the loads and the findings follow.
(() => {
  'use strict';

  document.addEventListener('click', (e) => {
    const button = e.target.closest?.('.pi-card__carry-over');
    if (!button) { return; }
    // A follow-up task closes the task: only after confirmation. The text is not in "data-confirm",
    // where Redmine's own script would ask a second time.
    if (button.dataset.confirmText && !window.confirm(button.dataset.confirmText)) { return; }
    const { http, save } = window.PiBoard;
    const card = button.closest('.pi-card');
    const key = `task-${card.dataset.issueId}`;
    button.disabled = true;
    card.classList.add('pi-card--saving');
    save(key, () => http.send('POST', button.dataset.carryOverUrl,
      new URLSearchParams({ lock_version: card.dataset.lockVersion, iteration: button.dataset.iterationId }),
      document.getElementById('pi-board').dataset.moveError))
      .catch((error) => http.boardMessage(error.message, key))
      .finally(() => {
        button.disabled = false;
        card.classList.remove('pi-card--saving');
      });
  });
})();
