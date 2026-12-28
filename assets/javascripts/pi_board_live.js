// Live updates over a websocket. The server only says that the plan of
// this project changed; the board then refreshes as when it polls, through the
// same permission-checked requests. Action Cable's client reconnects by itself,
// and if the websocket never opens the board keeps polling, without a message.
(() => {
  'use strict';

  document.addEventListener('DOMContentLoaded', () => {
    const live = document.getElementById('pi-board-live');
    if (!live || !window.WebSocket) { return; }
    import(live.dataset.clientUrl).then((cable) => {
      cable.createConsumer(live.dataset.cableUrl).subscriptions.create(
        { channel: 'PiBoardChannel', project_id: live.dataset.projectId },
        { received: () => window.PiBoard.refresh() }
      );
    }).catch(() => { /* no live updates: polling goes on */ });
  });
})();
