// The breakdown of a PI-Feature: its tasks with their sums, a form to add tasks typed as name and days,
// and lists to give a task a person or an iteration. It shows what the board's data has (PiBoardData), so
// it opens at once and follows the board. Several people work in it at the same time: what others change is
// taken over cell by cell, but never into the list someone is in or whose change is not saved yet.
(() => {
  'use strict';

  const { http, save, saving, grid, render: { el, urlOf } } = window.PiBoard;
  const dialog = () => document.getElementById('pi-board-breakdown');
  const part = (name) => dialog().querySelector(`.pi-breakdown__${name}`);
  const open = (id) => dialog().open && dialog().dataset.featureId === id;

  const keyOf = (id) => `task-${id}`;
  const lists = (row) => [...row.querySelectorAll('.pi-breakdown__assign')];
  // The lists whose choice was refused, by id: until the next refresh they show what is there now, also while the user is in them.
  const refused = new Set();
  const inUse = (list) => !refused.has(list.id) && (list === document.activeElement || saving(keyOf(list.dataset.issueId)));

  // The list for a task's person or iteration ("assignee", "iteration"). The choice "none" is the empty entry; what the task
  // has now is always in it, also a person without a lane or a locked iteration.
  const choice = (task, field, options) => {
    const now = task[`${field}_id`] ?? '';
    const all = [['', '–'], ...options];
    if (!all.some(([value]) => value === now)) { all.push([now, task[field]]); }
    return el('select', { class: 'pi-breakdown__assign', data: { issueId: task.id, saved: now },
                          attrs: { id: `assign_${field}_${task.id}`, name: `${field}_id`, 'aria-label': dialog().dataset[field] } },
      all.map(([value, text]) => el('option', { text, attrs: { value, selected: value === now ? 'selected' : null } })));
  };

  // A task with the lists if it can be planned here: not one that is done, or in an iteration of another PI, because
  // the request always sets the iteration and would take it out of that PI.
  const rowOf = (task, data) => {
    const free = data.editable && !task.closed && (!task.iteration_id || data.columns.some(({ id }) => id === task.iteration_id));
    const iterations = data.columns.filter((column) => !column.locked).map(({ id, name }) => [id, name]);
    const plan = free ? [choice(task, 'assignee', data.assignees), choice(task, 'iteration', iterations)]
      : [task.assignee_id ? task.assignee : '–', task.iteration || '–'];
    return el('tr', {
      class: ['pi-breakdown__row', task.closed && 'pi-breakdown__row--closed'],
      data: { taskId: task.id, lockVersion: task.lock_version }
    }, [
      el('td', {}, [el('a', { text: `#${task.id}`, attrs: { href: urlOf(data, 'issue', task.id), target: '_blank', rel: 'noopener' } })]),
      ...[task.subject, task.days || '–', ...plan].map((content) => el('td', {}, [content]))
    ]);
  };

  // Takes a row over as it is now (null: gone), cell by cell where it differs, but never the list the user is in. If
  // someone else changed what that list shows, the row waits as it is until the user leaves it (waiting).
  const waiting = new Map();
  const takeRow = (row, now) => {
    const id = row.dataset.taskId;
    const fresh = now ? lists(now) : [];
    const seen = lists(row).filter(inUse);
    waiting.delete(id);
    if (seen.some((list) => fresh.find((other) => other.id === list.id)?.dataset.saved !== list.dataset.saved)) {
      waiting.set(id, now);
      return;
    }
    if (!now) { row.remove(); return; }
    if (row.cells.length !== now.cells.length) { row.replaceWith(now); return; }
    row.className = now.className;
    row.dataset.lockVersion = now.dataset.lockVersion;
    const focused = row.contains(document.activeElement) && document.activeElement.id;
    [...row.cells].forEach((cell, i) => {
      if (seen.some((list) => cell.contains(list))) { return; }
      if (cell.innerHTML !== now.cells[i].innerHTML) { cell.innerHTML = now.cells[i].innerHTML; }
    });
    if (focused) { document.getElementById(focused)?.focus(); }
  };

  const showSums = (sums, empty) => {
    part('none').hidden = !empty;
    part('estimate').hidden = !sums.estimate;
    part('estimate').lastElementChild.textContent = sums.estimate;
    part('sum').lastElementChild.textContent = sums.tasks;
    part('gap').className = `pi-breakdown__gap pi-breakdown__gap--${sums.state}`;
    part('gap').textContent = sums.gap;
    part('gap').hidden = !sums.estimate;
    part('no-estimate').hidden = Boolean(sums.estimate);
  };

  // The tasks added here that the board does not show yet, by number, and what each row was drawn from.
  const added = new Map();
  const drawn = new Map();

  // Shows the breakdown as the board's data has it: the sums, and the rows of the tasks that changed.
  const show = (data) => {
    const feature = data.features[dialog().dataset.featureId];
    if (!feature) { return; } // someone took it out of the PI meanwhile
    const known = [...feature.task_ids.map((id) => data.cards[id]), ...feature.elsewhere];
    known.forEach(({ id }) => added.delete(id));
    const tasks = [...known, ...added.values()].sort((a, b) => a.id - b.id);
    part('title').lastElementChild.textContent = feature.subject;
    showSums(feature.sums, !tasks.length);
    const gone = new Map([...part('rows').querySelectorAll('[data-task-id]')].map((row) => [Number(row.dataset.taskId), row]));
    tasks.forEach((task) => {
      const row = gone.get(task.id);
      gone.delete(task.id);
      const before = drawn.get(task.id);
      if (row && before?.task === task && before.people === data.assignees) { return; }
      drawn.set(task.id, { task, people: data.assignees });
      if (row) { takeRow(row, rowOf(task, data)); } else { part('rows').insertBefore(rowOf(task, data), part('row--new')); }
    });
    gone.forEach((row) => takeRow(row, null));
  };

  const openFor = (id) => {
    const data = grid.data();
    const feature = data.features[id];
    dialog().dataset.featureId = id;
    [waiting, added, drawn, refused].forEach((kept) => kept.clear());
    part('rows').replaceChildren();
    part('title').replaceChildren(`${dialog().dataset.title.replace('__ID__', id)} `, el('a', { attrs: { href: urlOf(data, 'issue', id) } }));
    const form = part('form');
    if (form) {
      const trackers = data.trackers[feature.project_id] || []; // none once the user lost "Edit program board"
      form.reset();
      form.hidden = !trackers.length;
      part('no-tracker').hidden = trackers.length > 0;
      part('tracker').replaceChildren(...trackers.map(([value, text]) => el('option', { text, attrs: { value } })));
      http.hideMessage(part('message'));
    }
    show(data);
    if (!dialog().open) { dialog().showModal(); }
    part('name')?.focus();
  };

  // Puts a task that was refused back into the form, to correct it there.
  const restore = (form, typed, row) => {
    Object.entries(typed).forEach(([name, value]) => { form.elements[name].value = value; });
    row.remove();
    form.elements.subject.focus();
  };

  // The type, the name and the estimate are separate fields: the estimate is not read from the name.
  // The task shows in the list at once, marked as not saved yet, and the form is free for the next
  // one. Refused, it comes back into the form, or stays in the list with the reason while the next
  // one is being typed.
  const submit = (form) => {
    const typed = Object.fromEntries(new FormData(form));
    if (!typed.subject.trim() && !typed.days.trim()) { return; }
    const { featureId, saving: text, error: fallback, restore: again, fullFormLabel: label } = dialog().dataset;
    const key = `feature-${featureId}`;
    http.hideMessage(part('message'), key);
    const state = el('td', { class: 'pi-breakdown__state', text, attrs: { colspan: 2 } });
    const row = el('tr', { class: ['pi-breakdown__row', 'pi-breakdown__row--new'] },
      [el('td', { text: '…' }), el('td', { text: typed.subject }), el('td', { text: typed.days }), state]);
    part('rows').append(row);
    ['subject', 'days'].forEach((name) => { form.elements[name].value = ''; });
    form.elements.subject.focus();
    save(key, () => http.send('POST', urlOf(grid.data(), 'tasks', featureId), new URLSearchParams(typed), fallback))
      .then((task) => {
        row.remove();
        if (!open(featureId)) { return; }
        added.set(task.id, { ...task, subject: typed.subject, days: typed.days });
        show(grid.data());
      })
      .catch((error) => {
        const reason = `${typed.subject}: ${error.message}`;
        if (!open(featureId)) { http.boardMessage(reason, key); return; }
        if (!form.elements.subject.value && !form.elements.days.value) {
          restore(form, typed, row);
          http.showMessage(part('message'), reason, { url: error.data?.full_form_url, label, ...error.action, about: key });
          return;
        }
        row.classList.add('pi-breakdown__row--refused');
        state.replaceChildren(`${error.message} `, el('button', { class: 'pi-breakdown__restore', text: again, attrs: { type: 'button' } }));
        state.querySelector('button').addEventListener('click', () => restore(form, typed, row));
      });
  };

  // A task is given a person or an iteration: the same request as a drop on a lane, with only what
  // was chosen. It is sent when the change before it is saved, with the choice of that moment. When all
  // choices of the task are answered, its lists show what is saved, or after a refusal what the board shows.
  const assign = (select) => {
    const id = Number(select.dataset.issueId);
    const row = select.closest('.pi-breakdown__row');
    const { featureId, error: fallback } = dialog().dataset;
    const key = keyOf(id);
    http.hideMessage(part('message'), key);
    refused.delete(select.id);
    select.classList.add('pi-breakdown__assign--saving');
    save(key, () => {
      const { value } = select;
      if (value === select.dataset.saved) { return Promise.resolve(); }
      const { pi } = document.getElementById('pi-board').dataset;
      const body = new URLSearchParams({ [select.name]: value, pi, lock_version: row.dataset.lockVersion });
      return http.send('PATCH', urlOf(grid.data(), 'move', id), body, fallback).then(() => { select.dataset.saved = value; });
    }).catch((error) => {
      refused.add(select.id);
      if (open(featureId)) { http.showMessage(part('message'), error, { about: key }); } else { http.boardMessage(error, key); }
    }).finally(() => {
      if (saving(key)) { return; }
      lists(row).forEach((list) => {
        list.value = list.dataset.saved;
        list.classList.remove('pi-breakdown__assign--saving');
      });
      if (row.isConnected && lists(row).some((list) => refused.has(list.id))) { drawn.delete(id); show(grid.data()); }
    });
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const button = e.target.closest('.pi-backlog__breakdown, .pi-feature__breakdown, .pi-plan-check__breakdown');
    if (button && dialog()) { openFor(button.dataset.breakdown); return; }
    if (e.target.closest('.pi-breakdown-close') && dialog()) { dialog().close(); }
  });

  document.addEventListener('submit', (e) => {
    if (e.target.matches?.('.pi-breakdown__form')) {
      e.preventDefault();
      submit(e.target);
    }
  });

  // Enter adds the task in every field. The text fields and the button submit the form by
  // themselves; a list does not, so Enter in the type list submits it here.
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Enter' && e.target.matches?.('.pi-breakdown__tracker')) {
      e.preventDefault();
      e.target.form.requestSubmit();
    }
  });

  document.addEventListener('change', (e) => {
    if (e.target.matches?.('.pi-breakdown__assign')) { assign(e.target); }
  });

  // What waited because the user was in the row.
  document.addEventListener('focusout', (e) => {
    const row = e.target.closest?.('.pi-breakdown__row');
    if (row && !row.contains(e.relatedTarget) && waiting.has(row.dataset.taskId)) { takeRow(row, waiting.get(row.dataset.taskId)); }
  });

  document.addEventListener('pi-board:rendered', (e) => {
    if (dialog()?.open) { show(e.detail.data); }
    refused.clear();
  });
})();
