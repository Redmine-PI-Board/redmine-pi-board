// Live updates over a websocket. The server only says that the plan of
// this project changed; the board then refreshes as when it polls, through the
// same permission-checked requests. Action Cable's client reconnects by itself,
// and as long as the websocket is not open the board polls, without a message.
(() => {
  'use strict';

  document.addEventListener('DOMContentLoaded', () => {
    const live = document.getElementById('pi-board-live');
    if (!live || !window.WebSocket) { return; }
    import(live.dataset.clientUrl).then((cable) => {
      cable.createConsumer(live.dataset.cableUrl).subscriptions.create(
        { channel: 'PiBoardChannel', project_id: live.dataset.projectId },
        { connected: () => window.PiBoard.listen(live.dataset.everyProcess === 'true'),
          disconnected: () => window.PiBoard.listen(false),
          received: () => window.PiBoard.refresh() }
      );
    }).catch(() => { /* no live updates: polling goes on */ });
  });
})();
