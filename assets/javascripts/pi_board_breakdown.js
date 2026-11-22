(function () {
  'use strict';
  var pollTimer = null;
  var busy = false;

  function dialog() { return document.getElementById('pi-board-breakdown'); }
  function content() { return dialog().querySelector('.pi-breakdown-content'); }
  function breakdown() { return content().querySelector('.pi-breakdown'); }

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function fetchHtml(url) {
    return fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) {
        if (!response.ok) { throw new Error(dialog().dataset.error); }
        return response.text();
      });
  }

  function showMessage(errors, fullFormUrl) {
    var box = content().querySelector('.pi-breakdown__message');
    if (!box) { return; }
    box.textContent = errors.join(' ');
    if (fullFormUrl) {
      var link = document.createElement('a');
      link.href = fullFormUrl;
      link.target = '_blank';
      link.rel = 'noopener';
      link.textContent = dialog().dataset.fullFormLabel;
      box.appendChild(document.createTextNode(' '));
      box.appendChild(link);
    }
    box.hidden = false;
  }

  function hideMessage() {
    var box = content().querySelector('.pi-breakdown__message');
    if (box) { box.hidden = true; }
  }

  // Replaces only the live part (the feature, its tasks and the sums), so what
  // someone is typing in the form stays.
  function refreshLive() {
    var current = breakdown();
    if (!current) { return Promise.resolve(); }
    return fetchHtml(current.dataset.breakdownUrl).then(function (html) {
      var fresh = new DOMParser().parseFromString(html, 'text/html').querySelector('.pi-breakdown__live');
      var live = current.querySelector('.pi-breakdown__live');
      if (fresh && live) { live.innerHTML = fresh.innerHTML; }
    }).catch(function () {});
  }

  function stopPolling() {
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  }

  // Others add tasks too: check as often as the board does while the dialog is open.
  function startPolling() {
    stopPolling();
    var board = document.getElementById('pi-board');
    var seconds = board ? parseInt(board.dataset.refreshInterval, 10) : 0;
    if (seconds > 0) {
      pollTimer = setInterval(function () { if (!document.hidden && !busy) { refreshLive(); } }, seconds * 1000);
    }
  }

  function open(url) {
    return fetchHtml(url).then(function (html) {
      content().innerHTML = html;
      if (!dialog().open) { dialog().showModal(); }
      startPolling();
      var name = content().querySelector('.pi-breakdown__name');
      if (name) { name.focus(); }
    }).catch(function (err) {
      var message = document.querySelector('.pi-board-message');
      if (message) { message.textContent = err.message; message.hidden = false; }
    });
  }

  // The type, the name and the estimate are separate fields (PB-308): the estimate is not read
  // from the name. After a task is added, the name and the estimate are empty and the focus is in
  // the name; the type stays for the next task.
  function submit(form) {
    var name = form.querySelector('.pi-breakdown__name');
    var days = form.querySelector('.pi-breakdown__days');
    var tracker = form.querySelector('.pi-breakdown__tracker');
    var subject = name.value.trim();
    var estimate = days.value.trim();
    if (busy || (!subject && !estimate)) { return; }
    var body = new URLSearchParams();
    body.set('subject', subject);
    body.set('days', estimate);
    if (tracker) { body.set('tracker_id', tracker.value); }
    busy = true;
    var added = false;
    fetch(breakdown().dataset.createUrl, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(dialog().dataset.error); }
      return response.json().then(function (data) { return { ok: response.ok, data: data }; });
    }).then(function (result) {
      if (!result.ok) {
        showMessage(result.data.errors || [dialog().dataset.error], result.data.full_form_url);
        return;
      }
      added = true;
      name.value = '';
      days.value = '';
      hideMessage();
      busy = false;
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
      return refreshLive();
    }).catch(function (err) {
      showMessage([err.message || dialog().dataset.error]);
    }).finally(function () {
      busy = false;
      if (added) { name.focus(); }
    });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var button = e.target.closest('.pi-backlog__breakdown, .pi-feature__breakdown, .pi-plan-check__breakdown');
    if (button && dialog()) { open(button.dataset.breakdownUrl); return; }
    if (e.target.closest('.pi-breakdown-close') && dialog()) { dialog().close(); }
  });

  document.addEventListener('submit', function (e) {
    if (e.target.matches && e.target.matches('.pi-breakdown__form')) {
      e.preventDefault();
      submit(e.target);
    }
  });

  // Enter adds the task in every field. The text fields and the button submit the form by
  // themselves; a list does not, so Enter in the type list submits it here.
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && e.target.matches && e.target.matches('.pi-breakdown__tracker')) {
      e.preventDefault();
      e.target.form.requestSubmit();
    }
  });

  // PB-307: a task of the breakdown is given a person or an iteration from where the user is. It
  // sends the request of a drop on a lane (the same move address, the same checks and the same
  // protection against overwriting), with the person's team. The lists are set back on a refusal.
  function assignChanged(select) {
    var row = select.closest('tr');
    var other = row.querySelector('.pi-breakdown__assign[data-kind="' + (select.dataset.kind === 'assignee' ? 'iteration' : 'assignee') + '"]');
    var assignee = select.dataset.kind === 'assignee' ? select : other;
    var iteration = select.dataset.kind === 'iteration' ? select : other;
    var teams = assignee && assignee.dataset.teams ? JSON.parse(assignee.dataset.teams) : {};
    var body = new URLSearchParams();
    body.set('pi', select.dataset.pi);
    body.set('lock_version', select.dataset.lockVersion);
    body.set('assignee_id', assignee ? assignee.value : '');
    // The person's team, or the task's own if the person has none or nobody is chosen: an empty team
    // would clear the task's team.
    var team = assignee && assignee.value ? teams[assignee.value] : '';
    body.set('team_id', team || (assignee ? assignee.dataset.currentTeam : '') || '');
    body.set('iteration_id', iteration ? iteration.value : '');
    if (busy) { return; }
    busy = true;
    fetch(select.dataset.moveUrl, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(dialog().dataset.error); }
      return response.json().then(function (data) { return { ok: response.ok, data: data }; });
    }).then(function (result) {
      if (!result.ok) {
        showMessage(result.data.errors || [dialog().dataset.error]);
        return;
      }
      hideMessage();
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
    }).catch(function (err) {
      showMessage([err.message || dialog().dataset.error]);
    }).finally(function () {
      busy = false;
      refreshLive();
    });
  }

  document.addEventListener('change', function (e) {
    if (e.target.matches && e.target.matches('.pi-breakdown__assign')) { assignChanged(e.target); }
  });

  document.addEventListener('close', function (e) {
    if (e.target && e.target.id === 'pi-board-breakdown') { stopPolling(); }
  }, true);
})();
