// Live updates over a websocket. The server sends the parts of the board that changed or only says that something did
// (PiBoardAudience); pi_board_refresh.js takes them over or asks as when it polls. Action Cable's client reconnects by
// itself, and as long as the websocket is not open the board polls, without a message.
(() => {
  'use strict';

  document.addEventListener('DOMContentLoaded', () => {
    const live = document.getElementById('pi-board-live');
    if (!live || !window.WebSocket) { return; }
    const { clientUrl, cableUrl, everyProcess, projectId, view, language } = live.dataset;
    import(clientUrl).then((cable) => {
      cable.createConsumer(cableUrl).subscriptions.create(
        { channel: 'PiBoardChannel', project_id: projectId, view, language },
        { connected: () => window.PiBoard.listen(everyProcess === 'true'),
          disconnected: () => window.PiBoard.listen(false),
          received: (message) => window.PiBoard.hear(message) }
      );
    }).catch(() => { /* no live updates: polling goes on */ });
  });
})();
