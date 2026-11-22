(function () {
  'use strict';
  var timer = null;
  var busy = false;

  function dialog() { return document.getElementById('pi-board-cell-task'); }
  function form() { return dialog().querySelector('.pi-cell-task__form'); }

  function csrf() {
    var token = document.querySelector('meta[name="csrf-token"]');
    return token ? token.content : '';
  }

  function message(text, fullFormUrl) {
    var box = dialog().querySelector('.pi-cell-task__message');
    box.textContent = text;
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

  function clearErrors() {
    form().querySelectorAll('.pi-cell-task__error').forEach(function (span) { span.textContent = ''; span.hidden = true; });
    var box = dialog().querySelector('.pi-cell-task__message');
    box.textContent = '';
    box.hidden = true;
  }

  // The features of the PI are a list; the search narrows it. Options that do
  // not match are taken out of the list and put back later, as Safari shows
  // hidden options (WebKit bug 255335).
  var features = null;

  function filterFeatures(term) {
    var list = form().elements.feature_id;
    if (!features) { features = Array.prototype.slice.call(list.options); }
    var selected = list.value;
    list.textContent = '';
    features.forEach(function (option) {
      if (term === '' || option.text.toLowerCase().indexOf(term) !== -1) { list.appendChild(option); }
    });
    list.value = selected;
  }

  // Team, iteration and person come from the cell the action was in.
  function open(button) {
    var d = dialog();
    if (!d) { return; }
    var f = form();
    filterFeatures('');
    f.reset();
    clearErrors();
    f.querySelector('.pi-cell-task__chosen').textContent = '';
    f.querySelector('.pi-cell-task__results').textContent = '';
    f.elements.team_id.value = button.dataset.teamId || '';
    f.elements.iteration_id.value = button.dataset.iterationId || '';
    f.elements.assignee_id.value = button.dataset.assigneeId || '';
    d.showModal();
    f.elements.subject.focus();
  }

  function renderResults(tasks) {
    var list = form().querySelector('.pi-cell-task__results');
    list.textContent = '';
    tasks.forEach(function (task) {
      var item = document.createElement('li');
      item.appendChild(document.createTextNode('#' + task.id + ' ' + task.subject + ' (' + [task.team, task.iteration].join(', ') + ') '));
      var add = document.createElement('button');
      add.type = 'button';
      add.className = 'pi-cell-task__pick';
      add.dataset.id = task.id;
      add.dataset.label = '#' + task.id + ' ' + task.subject;
      add.textContent = dialog().dataset.addLabel;
      item.appendChild(add);
      list.appendChild(item);
    });
  }

  function searchTasks(query) {
    var d = dialog();
    var url = new URL(d.dataset.searchUrl, window.location.href);
    url.searchParams.set('pi', d.dataset.pi);
    url.searchParams.set('q', query.value);
    fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) { return response.ok ? response.json() : []; })
      .then(renderResults)
      .catch(function () {});
  }

  function choose(button) {
    var chosen = form().querySelector('.pi-cell-task__chosen');
    if (chosen.querySelector('[data-id="' + button.dataset.id + '"]')) { return; }
    var item = document.createElement('li');
    item.dataset.id = button.dataset.id;
    item.appendChild(document.createTextNode(button.dataset.label + ' '));
    var remove = document.createElement('button');
    remove.type = 'button';
    remove.className = 'pi-cell-task__unpick';
    remove.textContent = dialog().dataset.removeLabel;
    item.appendChild(remove);
    chosen.appendChild(item);
  }

  // A missing or wrong field is named next to it; anything else, such as Redmine's own messages, stands on top.
  function showErrors(data) {
    var fields = data.fields || {};
    var named = [];
    Object.keys(fields).forEach(function (name) {
      var span = form().querySelector('.pi-cell-task__error[data-field="' + name + '"]');
      if (span) { span.textContent = fields[name]; span.hidden = false; named.push(fields[name]); }
    });
    var rest = (data.errors || []).filter(function (text) { return named.indexOf(text) === -1; });
    if (rest.length || named.length === 0) { message(rest.join(' ') || dialog().dataset.error, data.full_form_url); }
  }

  function submit() {
    if (busy) { return; }
    var d = dialog();
    var f = form();
    var body = new URLSearchParams(new FormData(f));
    f.querySelectorAll('.pi-cell-task__chosen li').forEach(function (item) { body.append('predecessor_ids[]', item.dataset.id); });
    clearErrors();
    busy = true;
    fetch(d.dataset.createUrl, {
      method: 'POST',
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrf(), 'X-Requested-With': 'XMLHttpRequest' },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(d.dataset.error); }
      return response.json().then(function (data) { return { ok: response.ok, data: data }; });
    }).then(function (result) {
      if (!result.ok) { showErrors(result.data); return; }
      d.close();
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
    }).catch(function (err) {
      message(err.message || d.dataset.error);
    }).finally(function () { busy = false; });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var add = e.target.closest('.pi-cell__add-task');
    if (add) { open(add); return; }
    var pick = e.target.closest('.pi-cell-task__pick');
    if (pick) { choose(pick); return; }
    var unpick = e.target.closest('.pi-cell-task__unpick');
    if (unpick) { unpick.closest('li').remove(); return; }
    if (e.target.closest('.pi-cell-task__close') && dialog()) { dialog().close(); }
  });

  document.addEventListener('input', function (e) {
    if (!e.target.matches) { return; }
    if (e.target.matches('.pi-cell-task__feature-query')) { filterFeatures(e.target.value.trim().toLowerCase()); }
    if (e.target.matches('.pi-cell-task__pred-query')) {
      var box = e.target;
      clearTimeout(timer);
      timer = setTimeout(function () { searchTasks(box); }, 250);
    }
  });

  // Enter in a search field must not create the task.
  document.addEventListener('keydown', function (e) {
    if (e.key === 'Enter' && e.target.matches &&
        e.target.matches('.pi-cell-task__feature-query, .pi-cell-task__pred-query')) { e.preventDefault(); }
  });

  document.addEventListener('submit', function (e) {
    if (e.target.matches && e.target.matches('.pi-cell-task__form')) { e.preventDefault(); submit(); }
  });
})();
