(function () {
  'use strict';
  var target = null;   // { url, method, lockVersion } of the absence the dialog saves

  function dialog() { return document.getElementById('pi-board-absence'); }
  function form() { return dialog().querySelector('.pi-absence-form'); }

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function showMessage(text) {
    var box = form().querySelector('.pi-absence-form__message');
    box.textContent = text;
    box.hidden = false;
  }

  // Opens the dialog for a new absence of a person (the lane's button) or for
  // the dates of an existing one (its bar).
  function open(source) {
    var data = source.dataset;
    var existing = !!data.updateUrl;
    target = existing ? { url: data.updateUrl, method: 'PATCH', lockVersion: data.lockVersion }
                      : { url: dialog().dataset.createUrl, method: 'POST', userId: data.userId };
    form().querySelector('.pi-absence-form__title').textContent = dialog().dataset.title.replace('%{name}', data.name);
    form().elements.start_date.value = data.startDate || '';
    form().elements.due_date.value = data.dueDate || '';
    form().querySelector('.pi-absence-form__message').hidden = true;
    var link = form().querySelector('.pi-absence-form__issue');
    link.hidden = !existing;
    if (existing) { link.href = data.issueUrl; }
    if (!dialog().open) { dialog().showModal(); }
  }

  function save() {
    var body = new URLSearchParams();
    body.set('start_date', form().elements.start_date.value);
    body.set('due_date', form().elements.due_date.value);
    if (target.userId) { body.set('user_id', target.userId); }
    if (target.lockVersion) { body.set('lock_version', target.lockVersion); }
    fetch(target.url, {
      method: target.method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(''); }
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
      });
    }).then(function () {
      dialog().close();
      // The board's own refresh draws the bar and the new capacities (its stamp covers absences).
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
    }).catch(function (err) {
      showMessage(err.message || dialog().dataset.error);
    });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest || !dialog()) { return; }
    var source = e.target.closest('.pi-lane__absence, .pi-absence[data-update-url]');
    if (source) { open(source); return; }
    if (e.target.closest('.pi-absence-close')) { dialog().close(); }
  });

  document.addEventListener('submit', function (e) {
    if (e.target.matches && e.target.matches('.pi-absence-form')) {
      e.preventDefault();
      save();
    }
  });
})();
