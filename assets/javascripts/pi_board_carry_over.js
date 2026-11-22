// "Carry over" on a card of an ended iteration (PB-702): one action moves the
// task to the next iteration through the board's write path, then the board
// refreshes, so the card, the loads and the findings follow.
(() => {
  'use strict';

  const message = (text) => {
    const box = document.querySelector('.pi-board-message');
    if (!box) { return; }
    box.textContent = text;
    box.hidden = !text;
  };

  const refreshBoard = () => document.querySelector('.pi-board-refresh')?.click();

  document.addEventListener('click', (e) => {
    const button = e.target.closest?.('.pi-card__carry-over');
    if (!button) { return; }
    // A follow-up task closes the task (PB-703): only after confirmation.
    if (button.dataset.confirm && !window.confirm(button.dataset.confirm)) { return; }
    const card = button.closest('.pi-card');
    const body = new URLSearchParams({ lock_version: card.dataset.lockVersion });
    button.disabled = true;
    card.classList.add('pi-card--saving');
    window.PiBoard.http.send('POST', button.dataset.carryOverUrl, body, document.getElementById('pi-board').dataset.moveError)
      .then(() => message(''))
      .catch((error) => message(error.message))
      .finally(() => {
        button.disabled = false;
        card.classList.remove('pi-card--saving');
        refreshBoard();
      });
  });
})();
