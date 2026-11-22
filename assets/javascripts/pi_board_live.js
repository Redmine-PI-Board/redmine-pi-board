// PB-907: live updates over a websocket. The server only says that the plan of
// this project changed; the board then refreshes as when it polls, through the
// same permission-checked requests. Action Cable's client reconnects by itself,
// and if the websocket never opens the board keeps polling, without a message.
(() => {
  'use strict';

  // One change can arrive as several messages (a task and its parent feature are
  // saved one after the other), so they make one refresh. Each board waits a
  // random 0.3 to 2 seconds, so that the open boards do not all ask the server
  // in the same moment.
  let timer = null;
  const refresh = () => {
    if (timer) { return; }
    timer = setTimeout(() => {
      timer = null;
      document.querySelector('.pi-board-refresh')?.click();
    }, 300 + Math.random() * 1700);
  };

  document.addEventListener('DOMContentLoaded', () => {
    const live = document.getElementById('pi-board-live');
    if (!live || !window.WebSocket) { return; }
    import(live.dataset.clientUrl).then((cable) => {
      cable.createConsumer(live.dataset.cableUrl).subscriptions.create(
        { channel: 'PiBoardChannel', project_id: live.dataset.projectId },
        { received: refresh }
      );
    }).catch(() => { /* no live updates: polling goes on */ });
  });
})();
