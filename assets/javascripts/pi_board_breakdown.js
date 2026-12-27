// The breakdown of a PI-Feature: its tasks with their sums, a form to add tasks typed as name and
// days, and lists to give a task a person or an iteration. Several people work in it at the same
// time: what others change is taken over cell by cell, but never into the list someone is in or
// whose change is not saved yet.
(() => {
  'use strict';

  const { http, save, saving, saves } = window.PiBoard;
  const dialog = () => document.getElementById('pi-board-breakdown');
  const content = () => dialog().querySelector('.pi-breakdown-content');
  const breakdown = () => content().querySelector('.pi-breakdown');
  const rows = (root) => [...root.querySelectorAll('.pi-breakdown__row[data-task-id]')];
  const messageBox = () => content().querySelector('.pi-breakdown__message');

  // Says why a change (about, a key of PiBoard.save) was refused where the user is now: in the breakdown,
  // or on the board if they left it.
  const tell = (element, about, text, url) => {
    if (messageBox() && dialog().open && element.isConnected) {
      http.showMessage(messageBox(), text, { url, label: dialog().dataset.fullFormLabel, about });
    } else {
      http.boardMessage(text, about);
    }
  };

  const keyOf = (id) => `task-${id}`;
  const lists = (row) => [...row.querySelectorAll('.pi-breakdown__assign')];
  // A list whose choice was refused shows what is there now, also while the user is in it.
  const inUse = (list) => !list.dataset.refused && (list === document.activeElement || saving(keyOf(list.dataset.issueId)));

  // Takes a row of the server over, cell by cell where it differs, but never the list the user is in. If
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
    // A task that was just added has no lists yet.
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

  // Takes the server's answer over: the title and the sums as they are, and row by row what changed.
  const merge = (fresh) => {
    const list = breakdown().querySelector('.pi-breakdown__rows');
    const known = new Map(rows(list).map((row) => [row.dataset.taskId, row]));
    breakdown().dataset.lockVersion = fresh.dataset.lockVersion;
    ['.pi-breakdown__title', '.pi-breakdown__sums'].forEach((part) => {
      const old = breakdown().querySelector(part);
      const now = fresh.querySelector(part);
      if (old.innerHTML !== now.innerHTML) { old.innerHTML = now.innerHTML; }
    });
    rows(fresh).forEach((now) => {
      const row = known.get(now.dataset.taskId);
      known.delete(now.dataset.taskId);
      if (row) { takeRow(row, now); } else { list.insertBefore(now, list.querySelector('.pi-breakdown__row--new')); }
    });
    known.forEach((gone) => takeRow(gone, null));
  };

  // One read at a time. An answer from before a change of this board was saved is asked for again.
  let reading = false;
  let again = false;
  const reread = () => {
    if (reading) { again = true; return; }
    reading = true;
    again = false;
    const current = breakdown();
    const before = saves();
    http.html(current.dataset.breakdownUrl, dialog().dataset.error).then((html) => {
      if (current !== breakdown()) { return; }
      if (before !== saves()) { again = true; return; }
      merge(new DOMParser().parseFromString(html, 'text/html').querySelector('.pi-breakdown'));
    }).catch(() => {}).finally(() => {
      reading = false;
      if (again && dialog().open) { reread(); }
    });
  };

  const open = (url) => http.html(url, dialog().dataset.error).then((html) => {
    content().innerHTML = html;
    waiting.clear();
    if (!dialog().open) { dialog().showModal(); }
    content().querySelector('.pi-breakdown__name')?.focus();
  }).catch((error) => http.boardMessage(error.message));

  // Whether the board knows a newer version of the feature (a task was added or left it) or of one of its
  // tasks, or shows no card for one of them, such as a task of another PI. Both numbers of a version,
  // Redmine's lock version and its last history entry, only grow.
  const numbers = (version) => String(version).split('-').map(Number);
  const newer = (issue, shown) => {
    const seen = numbers(shown.dataset.lockVersion);
    return numbers(issue.lock_version).some((number, i) => number > seen[i]);
  };
  const outdated = (data) => {
    const group = data.backlog?.groups.find((g) => g.feature && String(g.feature.id) === breakdown().dataset.featureId);
    return !group || newer(group.feature, breakdown()) || rows(breakdown()).some((row) => {
      const card = data.cards[row.dataset.taskId];
      return !card || newer(card, row);
    });
  };

  // Puts a task that was refused back into the form, to correct it there.
  const restore = (form, typed, row) => {
    Object.entries(typed).forEach(([name, value]) => { form.elements[name].value = value; });
    row?.remove();
    form.elements.subject.focus();
  };

  // The type, the name and the estimate are separate fields: the estimate is not read from the name.
  // The task shows in the list at once, marked as not saved yet, and the form is free for the next
  // one. Refused, it comes back into the form, or stays in the list with the reason while the next
  // one is being typed.
  const submit = (form) => {
    const typed = Object.fromEntries(new FormData(form));
    const { el } = window.PiBoard.render;
    if (!typed.subject.trim() && !typed.days.trim()) { return; }
    const key = `feature-${breakdown().dataset.featureId}`;
    http.hideMessage(messageBox(), key);
    const state = el('td', { class: 'pi-breakdown__state', text: dialog().dataset.saving, attrs: { colspan: 2 } });
    const row = el('tr', { class: ['pi-breakdown__row', 'pi-breakdown__row--new'] },
      [el('td', { text: '…' }), el('td', { text: typed.subject }), el('td', { text: typed.days }), state]);
    breakdown().querySelector('.pi-breakdown__rows').append(row);
    form.elements.subject.value = '';
    form.elements.days.value = '';
    form.elements.subject.focus();
    const url = breakdown().dataset.createUrl;
    save(key, () => http.send('POST', url, new URLSearchParams(typed), dialog().dataset.error))
      .then(({ id }) => {
        // The next read replaces this row by the saved one, as it has its number. The saved one is here
        // already if a read that began meanwhile was answered first.
        if (rows(breakdown()).some((other) => other.dataset.taskId === String(id))) { row.remove(); }
        row.dataset.taskId = id;
        row.classList.remove('pi-breakdown__row--new');
        reread();
      })
      .catch((error) => {
        const free = !form.elements.subject.value && !form.elements.days.value;
        if (free || !form.isConnected || !dialog().open) {
          restore(form, typed, row);
          tell(form, key, `${typed.subject}: ${error.message}`, error.data?.full_form_url);
          return;
        }
        row.classList.add('pi-breakdown__row--refused');
        state.replaceChildren(`${error.message} `, el('button', { class: 'pi-breakdown__restore', text: dialog().dataset.restore, attrs: { type: 'button' } }));
        state.querySelector('button').addEventListener('click', () => restore(form, typed, row));
      });
  };

  // A task is given a person or an iteration: the same request as a drop on a lane, with only what
  // was chosen. It is sent when the change before it is saved, with the choice of that moment. When all
  // choices of the task are answered, its lists show what is saved; after a refusal the row is read
  // again, because someone else may have changed it.
  const assign = (select) => {
    const { issueId, moveUrl, pi } = select.dataset;
    const row = select.closest('.pi-breakdown__row');
    const key = keyOf(issueId);
    http.hideMessage(messageBox(), key);
    select.classList.add('pi-breakdown__assign--saving');
    save(key, () => {
      const { value } = select;
      if (value === select.dataset.saved) { return Promise.resolve(); }
      const body = new URLSearchParams({ [select.name]: value, pi, lock_version: row.dataset.lockVersion });
      return http.send('PATCH', moveUrl, body, dialog().dataset.error).then(() => { select.dataset.saved = value; });
    }).catch((error) => {
      select.dataset.refused = 'true';
      tell(select, key, error.message);
    }).finally(() => {
      if (saving(key)) { return; }
      lists(row).forEach((list) => {
        list.value = list.dataset.saved;
        list.classList.remove('pi-breakdown__assign--saving');
      });
      if (row.isConnected && lists(row).some((list) => list.dataset.refused)) { reread(); }
    });
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const button = e.target.closest('.pi-backlog__breakdown, .pi-feature__breakdown, .pi-plan-check__breakdown');
    if (button && dialog()) { open(button.dataset.breakdownUrl); return; }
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

  // Others change its tasks too: the open dialog is read again when the board shows that one of them did.
  document.addEventListener('pi-board:rendered', (e) => {
    if (dialog()?.open && breakdown() && outdated(e.detail.data)) { reread(); }
  });
})();
