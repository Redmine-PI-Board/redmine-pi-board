(function () {
  'use strict';
  var busy = false;

  function dialog() { return document.getElementById('pi-board-card-panel'); }
  function content() { return dialog().querySelector('.pi-card-panel-content'); }
  function panel() { return content().querySelector('.pi-card-panel'); }

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function message(text) {
    var box = content().querySelector('.pi-card-panel__message');
    if (box) { box.textContent = text; box.hidden = false; }
  }

  // What the form showed on opening, so that only changed fields are saved.
  function rememberOriginals() {
    var form = content().querySelector('.pi-card-panel__form');
    if (!form) { return; }
    Array.prototype.forEach.call(form.elements, function (field) { if (field.name) { field.dataset.original = field.value; } });
  }

  function open(url) {
    return fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) {
        if (!response.ok) { throw new Error(dialog().dataset.error); }
        return response.text();
      }).then(function (html) {
        content().innerHTML = html;
        rememberOriginals();
        if (!dialog().open) { dialog().showModal(); }
      }).catch(function (err) {
        var box = document.querySelector('.pi-board-message');
        if (box) { box.textContent = err.message; box.hidden = false; }
      });
  }

  // Only what the user changed is sent; the iteration and the team go along as chosen.
  function changedFields(form) {
    var body = new URLSearchParams();
    Array.prototype.forEach.call(form.elements, function (field) {
      if (!field.name || field.disabled || field.readOnly) { return; }
      var original = field.dataset.original;
      if (original !== undefined && original === field.value) { return; }
      body.set(field.name, field.value);
    });
    return body;
  }

  function submit(form) {
    if (busy) { return; }
    var body = changedFields(form);
    if (Array.from(body.keys()).length === 0) { message(dialog().dataset.unchanged || ''); return; }
    body.set('lock_version', panel().dataset.lockVersion);
    busy = true;
    fetch(panel().dataset.editUrl, {
      method: 'PATCH',
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(dialog().dataset.error); }
      return response.json().then(function (data) { return { ok: response.ok, data: data }; });
    }).then(function (result) {
      if (!result.ok) { message((result.data.errors || [dialog().dataset.error]).join(' ')); return; }
      dialog().close();
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
    }).catch(function (err) {
      message(err.message || dialog().dataset.error);
    }).finally(function () { busy = false; });
  }

  // A click on the card itself opens the panel: not on a link, a button or a field on it, and not
  // when the card was dragged.
  document.addEventListener('click', function (e) {
    if (!e.target.closest || !dialog()) { return; }
    var close = e.target.closest('.pi-card-panel__close');
    if (close) { dialog().close(); return; }
    var card = e.target.closest('.pi-card');
    if (!card || e.target.closest('a, button, input, select, textarea')) { return; }
    if (card.dataset.panelUrl) { open(card.dataset.panelUrl); }
  });

  document.addEventListener('submit', function (e) {
    if (e.target.matches && e.target.matches('.pi-card-panel__form')) { e.preventDefault(); submit(e.target); }
  });
})();
