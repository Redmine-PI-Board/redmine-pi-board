// "Carry over" on a card of an ended iteration (PB-702): one action moves the
// task to the next iteration through the board's write path, then the board
// refreshes, so the card, the loads and the findings follow.
(function () {
  'use strict';

  function message(text) {
    var box = document.querySelector('.pi-board-message');
    if (!box) { return; }
    box.textContent = text;
    box.hidden = !text;
  }

  function refreshBoard() {
    var button = document.querySelector('.pi-board-refresh');
    if (button) { button.click(); }
  }

  document.addEventListener('click', function (e) {
    var button = e.target.closest && e.target.closest('.pi-card__carry-over');
    if (!button) { return; }
    // A follow-up task closes the task (PB-703): only after confirmation.
    if (button.dataset.confirm && !window.confirm(button.dataset.confirm)) { return; }
    var card = button.closest('.pi-card');
    var token = document.querySelector('meta[name="csrf-token"]');
    var body = new URLSearchParams();
    body.set('lock_version', card.dataset.lockVersion);
    button.disabled = true;
    card.classList.add('pi-card--saving');
    fetch(button.dataset.carryOverUrl, {
      method: 'POST',
      credentials: 'same-origin',
      headers: {
        'Accept': 'application/json',
        'X-CSRF-Token': token ? token.content : '',
        'X-Requested-With': 'XMLHttpRequest'
      },
      body: body
    }).then(function (response) {
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
      });
    }).then(function () {
      message('');
    }).catch(function (err) {
      message(err.message || document.getElementById('pi-board').dataset.moveError);
    }).finally(function () {
      button.disabled = false;
      card.classList.remove('pi-card--saving');
      refreshBoard();
    });
  });
})();
