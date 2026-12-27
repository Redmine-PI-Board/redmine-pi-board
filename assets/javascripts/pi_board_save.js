// The saves of the board: every change goes through PiBoard.save, so that changes never overtake
// each other and the user can always tell whether they are saved. The changes of one task (key) are
// sent one after the other, each when the one before it is answered; those of other tasks at the
// same time. After each one the board is refreshed. Included after pi_board_http.js.
(() => {
  'use strict';

  const queues = new Map(); // key => { last: the promise of its last change, count: changes not answered yet }
  let answered = 0;
  let refused = false;

  // Every .pi-save-state on the page says it: saving, saved or refused (the reason is in a message).
  const showState = () => {
    const state = queues.size ? 'saving' : refused ? 'refused' : 'saved';
    document.querySelectorAll('.pi-save-state').forEach((element) => {
      if (element.dataset.state === state) { return; }
      element.dataset.state = state;
      element.textContent = element.dataset[state];
    });
  };

  // Leaving the page while a change is not answered yet could lose it, so the browser asks first. Only then:
  // a page that always listens for it is not kept for the browser's Back button.
  const askFirst = (e) => { e.preventDefault(); };

  // key: what is changed, such as "task-12". work: sends the change and returns its promise; it runs
  // when the changes of the same key before it are answered.
  const save = (key, work) => {
    const queue = queues.get(key) || { last: Promise.resolve(), count: 0 };
    queues.set(key, queue);
    queue.count += 1;
    window.addEventListener('beforeunload', askFirst);
    window.PiBoard.http.hideBoardMessage(key);
    if (queues.size === 1 && queue.count === 1) { refused = false; }
    const turn = queue.last.then(work);
    const settle = (failed) => {
      answered += 1;
      refused = refused || failed;
      queue.count -= 1;
      if (queue.count === 0) { queues.delete(key); }
      if (!queues.size) { window.removeEventListener('beforeunload', askFirst); }
      showState();
    };
    queue.last = turn.then(() => settle(false), () => settle(true));
    showState();
    void queue.last.then(() => window.PiBoard.refresh());
    return turn;
  };

  window.PiBoard = Object.assign(window.PiBoard || {}, {
    save,
    // Whether a change is not answered yet: of this key, or any.
    saving: (key) => (key === undefined ? queues.size > 0 : queues.has(key)),
    // The number of answered changes. Data asked for before a change was answered may show the plan
    // without it: if the number is another when the data arrives, it is asked for again.
    saves: () => answered
  });
})();
