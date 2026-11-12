(function () {
  'use strict';
  var currentUrl = null;   // the dependencies of the card the dialog shows
  var timer = null;

  function dialog() { return document.getElementById('pi-board-dependencies'); }
  function content() { return dialog().querySelector('.pi-deps-content'); }
  function board() { return document.getElementById('pi-board'); }

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function request(method, url, params) {
    return fetch(url, {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: params ? new URLSearchParams(params) : undefined
    });
  }

  // Loads the dependencies of the card into the dialog.
  function load(url) {
    currentUrl = url;
    return fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) {
        if (!response.ok) { throw new Error(dialog().dataset.error); }
        return response.text();
      }).then(function (html) { content().innerHTML = html; });
  }

  function showMessage(text) {
    var box = content().querySelector('.pi-deps__message');
    if (!box) { return; }
    box.textContent = text;
    box.hidden = false;
  }

  // The board's own refresh picks up the new badges (the change stamp covers relations).
  function refreshBoard() {
    var button = document.querySelector('.pi-board-refresh');
    if (button) { button.click(); }
  }

  function change(method, url, params) {
    return request(method, url, params).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(''); }
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
      });
    }).then(function () { return load(currentUrl); }).then(refreshBoard).catch(function (err) {
      showMessage(err.message || dialog().dataset.error);
    });
  }

  function renderResults(root, tasks) {
    var list = root.querySelector('.pi-deps__results');
    list.textContent = '';
    tasks.forEach(function (task) {
      var item = document.createElement('li');
      var label = document.createElement('span');
      label.textContent = '#' + task.id + ' ' + task.subject + ' (' + [task.team, task.iteration].join(', ') + ')';
      item.appendChild(label);
      ['predecessor', 'successor'].forEach(function (direction) {
        var button = document.createElement('button');
        button.type = 'button';
        button.className = 'pi-deps__add';
        button.dataset.otherId = task.id;
        button.dataset.direction = direction;
        button.textContent = dialog().dataset[direction + 'Label'];
        item.appendChild(button);
      });
      list.appendChild(item);
    });
  }

  function search(box) {
    var root = box.closest('.pi-deps');
    var url = new URL(root.dataset.searchUrl, window.location.href);
    url.searchParams.set('pi', board().dataset.pi);
    url.searchParams.set('q', box.value);
    url.searchParams.set('exclude', root.dataset.cardId);
    fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) { return response.ok ? response.json() : []; })
      .then(function (tasks) { renderResults(root, tasks); })
      .catch(function () {});
  }

  document.addEventListener('input', function (e) {
    if (!e.target.matches || !e.target.matches('.pi-deps__query')) { return; }
    var box = e.target;
    clearTimeout(timer);
    timer = setTimeout(function () { search(box); }, 250);
  });

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var open = e.target.closest('.pi-card__deps');
    if (open && dialog()) {
      load(open.dataset.dependenciesUrl).then(function () {
        if (!dialog().open) { dialog().showModal(); }
      }).catch(function (err) {
        var message = document.querySelector('.pi-board-message');
        if (message) { message.textContent = err.message; message.hidden = false; }
      });
      return;
    }
    var add = e.target.closest('.pi-deps__add');
    if (add) {
      var root = add.closest('.pi-deps');
      change('POST', root.dataset.addUrl, { other_id: add.dataset.otherId, direction: add.dataset.direction });
      return;
    }
    var remove = e.target.closest('.pi-deps__remove');
    if (remove) { change('DELETE', remove.dataset.removeUrl); return; }
    if (e.target.closest('.pi-deps-close') && dialog()) { dialog().close(); }
  });
})();
