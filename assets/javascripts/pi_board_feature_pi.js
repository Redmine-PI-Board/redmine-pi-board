(function () {
  'use strict';
  var searchTimer = null;
  var lastTerm = '';

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function send(method, url, params) {
    return fetch(url, {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: params ? new URLSearchParams(params) : undefined
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(''); }
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
        return data;
      });
    });
  }

  function refreshBoard() {
    var button = document.querySelector('.pi-board-refresh');
    if (button) { button.click(); }
  }

  function show(box, text) {
    if (box) { box.textContent = text; box.hidden = false; }
  }

  function boardMessage(text) {
    show(document.querySelector('.pi-board-message'), text);
  }

  function addDialog() { return document.getElementById('pi-board-add-feature'); }
  function newDialog() { return document.getElementById('pi-board-new-feature'); }

  function renderResults(dialog, features) {
    var list = dialog.querySelector('.pi-add-feature__results');
    list.textContent = '';
    if (features.length === 0) {
      var none = document.createElement('li');
      none.textContent = dialog.dataset.none;
      list.appendChild(none);
      return;
    }
    features.forEach(function (feature) {
      var item = document.createElement('li');
      item.appendChild(document.createTextNode('#' + feature.id + ' ' + feature.subject +
                                               ' (' + feature.project + ', ' + feature.pi + ') '));
      var button = document.createElement('button');
      button.type = 'button';
      button.className = 'pi-add-feature__add';
      button.textContent = dialog.dataset.addLabel;
      button.dataset.id = feature.id;
      button.dataset.lockVersion = feature.lock_version;
      item.appendChild(button);
      list.appendChild(item);
    });
  }

  function search(dialog) {
    var term = dialog.querySelector('.pi-add-feature__query').value.trim();
    lastTerm = term;
    if (!term) { dialog.querySelector('.pi-add-feature__results').textContent = ''; return; }
    var url = new URL(dialog.dataset.searchUrl, window.location.origin);
    url.searchParams.set('q', term);
    fetch(url, { credentials: 'same-origin', headers: { 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) {
        if (!response.ok) { throw new Error(dialog.dataset.error); }
        return response.json();
      }).then(function (features) {
        if (term === lastTerm) { renderResults(dialog, features); }
      }).catch(function (err) {
        show(dialog.querySelector('.pi-add-feature__message'), err.message);
      });
  }

  function openAdd() {
    var dialog = addDialog();
    if (!dialog) { return; }
    dialog.querySelector('.pi-add-feature__query').value = '';
    dialog.querySelector('.pi-add-feature__results').textContent = '';
    dialog.querySelector('.pi-add-feature__message').hidden = true;
    dialog.showModal();
    dialog.querySelector('.pi-add-feature__query').focus();
  }

  function openNew() {
    var dialog = newDialog();
    if (!dialog) { return; }
    dialog.querySelector('.pi-new-feature__message').hidden = true;
    dialog.showModal();
    dialog.querySelector('[name=subject]').focus();
  }

  function addFeature(button) {
    var dialog = addDialog();
    var url = dialog.dataset.addUrl.replace('__ID__', button.dataset.id);
    send('POST', url, { lock_version: button.dataset.lockVersion }).then(function () {
      dialog.close();
      refreshBoard();
    }).catch(function (err) {
      show(dialog.querySelector('.pi-add-feature__message'), err.message || dialog.dataset.error);
    });
  }

  function removeFeature(button) {
    if (!window.confirm(button.dataset.confirmText)) { return; }
    send('DELETE', button.dataset.removeUrl).then(refreshBoard).catch(function (err) {
      boardMessage(err.message || button.dataset.error);
    });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    if (e.target.closest('.pi-backlog__add-feature')) { openAdd(); return; }
    if (e.target.closest('.pi-backlog__new-feature')) { openNew(); return; }
    var add = e.target.closest('.pi-add-feature__add');
    if (add) { addFeature(add); return; }
    var remove = e.target.closest('.pi-backlog__remove-feature');
    if (remove) { removeFeature(remove); return; }
    var close = e.target.closest('.pi-dialog__close');
    if (close && close.closest('dialog')) { close.closest('dialog').close(); }
  });

  document.addEventListener('input', function (e) {
    if (!e.target.matches || !e.target.matches('.pi-add-feature__query')) { return; }
    clearTimeout(searchTimer);
    searchTimer = setTimeout(function () { search(addDialog()); }, 250);
  });

  document.addEventListener('submit', function (e) {
    if (!e.target.matches || !e.target.matches('.pi-new-feature__form')) { return; }
    e.preventDefault();
    var dialog = newDialog();
    var form = e.target;
    send('POST', dialog.dataset.createUrl, new FormData(form)).then(function () {
      form.reset();
      dialog.close();
      refreshBoard();
    }).catch(function (err) {
      show(dialog.querySelector('.pi-new-feature__message'), err.message || dialog.dataset.error);
    });
  });
})();
