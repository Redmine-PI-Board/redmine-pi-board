// PB-907: live updates over a websocket. The server only says that the plan of
// this project changed; the board then refreshes as when it polls, through the
// same permission-checked requests. Action Cable's client reconnects by itself,
// and if the websocket never opens the board keeps polling, without a message.
(function () {
  'use strict';

  // One change can arrive as several messages (a task and its parent feature are
  // saved one after the other), so messages within half a second make one refresh.
  var timer = null;
  function refresh() {
    clearTimeout(timer);
    timer = setTimeout(function () {
      var button = document.querySelector('.pi-board-refresh');
      if (button) { button.click(); }
    }, 500);
  }

  document.addEventListener('DOMContentLoaded', function () {
    var live = document.getElementById('pi-board-live');
    if (!live || !window.WebSocket) { return; }
    import(live.dataset.clientUrl).then(function (cable) {
      cable.createConsumer(live.dataset.cableUrl).subscriptions.create(
        { channel: 'PiBoardChannel', project_id: live.dataset.projectId },
        { received: refresh }
      );
    }).catch(function () { /* no live updates: polling goes on */ });
  });
})();
