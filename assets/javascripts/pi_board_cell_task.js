// "Add task" in a cell: a dialog for a new task under a PI-Feature of
// the PI, with the cell's team, iteration and person, and optional predecessors.
(() => {
  'use strict';

  let timer = null;
  const find = window.PiBoard.http.latest();

  const http = () => window.PiBoard.http;
  const dialog = () => document.getElementById('pi-board-cell-task');
  const form = () => dialog().querySelector('.pi-cell-task__form');
  const messageBox = () => dialog().querySelector('.pi-cell-task__message');

  const message = (what, fullFormUrl) => {
    http().showMessage(messageBox(), what, { url: fullFormUrl, label: dialog().dataset.fullFormLabel, about: 'new-task' });
  };

  const clearErrors = () => {
    form().querySelectorAll('.pi-cell-task__error').forEach((span) => { span.textContent = ''; span.hidden = true; });
    messageBox().textContent = '';
    messageBox().hidden = true;
  };

  // The features of the PI are a list; the search narrows it. Options that do
  // not match are taken out of the list and put back later, as Safari shows
  // hidden options (WebKit bug 255335).
  let features = [];

  // The PI-Features of the PI as the board's data has them now, so a feature added after the page
  // was loaded is offered too: the features of the PI backlog, without those of another PI.
  const currentFeatures = () => {
    const { backlog, features } = window.PiBoard.grid.data();
    return backlog.features.map((id) => features[id]).filter((feature) => !feature.spillover)
      .map((feature) => new Option(`#${feature.id} ${feature.subject}`, feature.id));
  };

  const filterFeatures = (term) => {
    const list = form().elements.feature_id;
    const selected = list.value;
    list.textContent = '';
    features.filter((option) => term === '' || option.text.toLowerCase().includes(term)).forEach((option) => list.appendChild(option));
    list.value = selected;
  };

  // Team, iteration and person come from the cell the action was in.
  const open = (button) => {
    const d = dialog();
    if (!d) { return; }
    const f = form();
    features = currentFeatures();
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
  };

  const renderResults = (tasks) => {
    const { el } = window.PiBoard.render;
    const items = tasks.map((task) => el('li', {}, [
      `#${task.id} ${task.subject} (${[task.team, task.iteration].join(', ')}) `,
      el('button', { class: 'pi-cell-task__pick', text: dialog().dataset.addLabel, attrs: { type: 'button' },
                     data: { id: task.id, label: `#${task.id} ${task.subject}` } })
    ]));
    form().querySelector('.pi-cell-task__results').replaceChildren(...(items.length ? items : [el('li', { text: dialog().dataset.none })]));
  };

  const searchTasks = (query) => {
    const d = dialog();
    // A search takes back its own message only: why the task was not created stays said.
    http().hideMessage(messageBox(), 'search');
    if (!query.value.trim()) { find(null); form().querySelector('.pi-cell-task__results').replaceChildren(); return; }
    const url = new URL(d.dataset.searchUrl, window.location.href);
    url.searchParams.set('pi', d.dataset.pi);
    url.searchParams.set('q', query.value);
    find(url, d.dataset.searchError, renderResults, (error) => http().showMessage(messageBox(), error, { about: 'search' }));
  };

  const choose = (button) => {
    const chosen = form().querySelector('.pi-cell-task__chosen');
    if (chosen.querySelector(`[data-id="${button.dataset.id}"]`)) { return; }
    const item = document.createElement('li');
    item.dataset.id = button.dataset.id;
    item.append(`${button.dataset.label} `);
    const remove = document.createElement('button');
    remove.type = 'button';
    remove.className = 'pi-cell-task__unpick';
    remove.textContent = dialog().dataset.removeLabel;
    item.appendChild(remove);
    chosen.appendChild(item);
  };

  // A missing or wrong field is named next to it; anything else, such as Redmine's own messages, stands on top.
  const showErrors = (error) => {
    if (error.action) { message(error); return; }
    const fields = error.data.fields || {};
    const named = [];
    Object.entries(fields).forEach(([name, text]) => {
      const span = form().querySelector(`.pi-cell-task__error[data-field="${name}"]`);
      if (span) { span.textContent = text; span.hidden = false; named.push(text); }
    });
    const rest = error.messages.filter((text) => !named.includes(text));
    if (rest.length || named.length === 0) { message(rest.join(' ') || dialog().dataset.error, error.data.full_form_url); }
  };

  const submit = () => {
    if (window.PiBoard.saving('new-task')) { return; } // pressed twice
    const d = dialog();
    const body = new URLSearchParams(new FormData(form()));
    form().querySelectorAll('.pi-cell-task__chosen li').forEach((item) => body.append('predecessor_ids[]', item.dataset.id));
    clearErrors();
    window.PiBoard.save('new-task', () => http().send('POST', d.dataset.createUrl, body, d.dataset.error))
      .then(() => d.close())
      .catch(showErrors);
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const add = e.target.closest('.pi-cell__add-task');
    if (add) { open(add); return; }
    const pick = e.target.closest('.pi-cell-task__pick');
    if (pick) { choose(pick); return; }
    const unpick = e.target.closest('.pi-cell-task__unpick');
    if (unpick) { unpick.closest('li').remove(); return; }
    if (e.target.closest('.pi-cell-task__close') && dialog()) { dialog().close(); }
  });

  document.addEventListener('input', (e) => {
    if (e.target.matches?.('.pi-cell-task__feature-query')) { filterFeatures(e.target.value.trim().toLowerCase()); }
    if (e.target.matches?.('.pi-cell-task__pred-query')) {
      const box = e.target;
      clearTimeout(timer);
      timer = setTimeout(() => searchTasks(box), 250);
    }
  });

  // Enter in a search field must not create the task.
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && e.target.matches?.('.pi-cell-task__feature-query, .pi-cell-task__pred-query')) { e.preventDefault(); }
  });

  document.addEventListener('submit', (e) => {
    if (e.target.matches?.('.pi-cell-task__form')) { e.preventDefault(); submit(); }
  });
})();
