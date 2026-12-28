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
      const consumer = cable.createConsumer(cableUrl);
      let accepted = false; // whether the server has accepted the websocket since it was opened
      consumer.subscriptions.create(
        { channel: 'PiBoardChannel', project_id: projectId, view, language },
        { connected: () => {
            accepted = true;
            window.PiBoard.listen(everyProcess === 'true');
          },
          // The server closes a websocket for good when the login it was opened with has ended. Its user may have signed
          // in again since, so it is opened once more; if it is not accepted then, when the board is answered again.
          disconnected: ({ willAttemptReconnect }) => {
            window.PiBoard.listen(false);
            if (accepted && !willAttemptReconnect) { consumer.connect(); }
            accepted = false;
          },
          received: (message) => window.PiBoard.hear(message) }
      );
      window.PiBoard.reconnect = () => consumer.connect(); // does nothing while the websocket is open
    }).catch(() => { /* no live updates: polling goes on */ });
  });
})();
