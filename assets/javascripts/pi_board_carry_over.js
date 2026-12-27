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
    const card = button.closest('.pi-card');
    const body = new URLSearchParams({ lock_version: card.dataset.lockVersion, iteration: button.dataset.iterationId });
    button.disabled = true;
    card.classList.add('pi-card--saving');
    window.PiBoard.http.send('POST', button.dataset.carryOverUrl, body, document.getElementById('pi-board').dataset.moveError)
      .then(() => window.PiBoard.http.hideBoardMessage())
      .catch((error) => window.PiBoard.http.boardMessage(error.message))
      .finally(() => {
        button.disabled = false;
        card.classList.remove('pi-card--saving');
        window.PiBoard.refresh({ changed: true });
      });
  });
})();
