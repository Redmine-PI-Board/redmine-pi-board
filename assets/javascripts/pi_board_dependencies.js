// The dependencies dialog of a card: lists them, finds tasks to add
// as predecessor or successor, and removes one, as Redmine relations.
(() => {
  'use strict';

  let currentUrl = null; // the dependencies of the card the dialog shows
  let timer = null;
  const find = window.PiBoard.http.latest();

  const dialog = () => document.getElementById('pi-board-dependencies');
  const content = () => dialog().querySelector('.pi-deps-content');
  const board = () => document.getElementById('pi-board');

  // Loads the dependencies of the card into the dialog.
  const load = (url, fallback = dialog().dataset.loadError) => {
    currentUrl = url;
    return window.PiBoard.http.html(url, fallback).then((html) => { content().innerHTML = html; });
  };

  // root: the dependencies a change was made in, in the dialog or in the Task tab of the side panel.
  const messageBox = (root) => root.querySelector('.pi-deps__message') || root.parentElement?.querySelector('.pi-deps__message');
  const showMessage = (error, root) => window.PiBoard.http.showMessage(messageBox(root), error);

  // The dependencies of a card as the server sends them (the URL pattern comes with the board's data).
  const urlOf = (cardId) => {
    const data = window.PiBoard.grid.data();
    return data.urls.dependencies.replace(data.urls.id, String(cardId));
  };

  // A change is shown where it was made: the dialog loads its card again, the Task tab swaps its list.
  // The button that was clicked goes with the old list, so the focus moves on to the search. If that fails, the change
  // is saved all the same, and the text says so.
  const reload = (root) => {
    const fallback = dialog().dataset.reloadError;
    if (!root || dialog().contains(root)) {
      return load(currentUrl, fallback).then(() => content().querySelector('.pi-deps__query')?.focus());
    }
    return window.PiBoard.http.html(urlOf(root.dataset.cardId), fallback).then((html) => {
      const fresh = document.createElement('div');
      fresh.innerHTML = html;
      const list = fresh.querySelector('.pi-deps');
      if (list) {
        root.replaceWith(list);
        list.querySelector('.pi-deps__query')?.focus();
      }
    });
  };

  // The board's refresh picks up the new badges (the change log covers relations).
  const change = (method, url, params, root) => {
    window.PiBoard.http.hideMessage(messageBox(root));
    window.PiBoard.save(`task-${root.dataset.cardId}`, () =>
      window.PiBoard.http.send(method, url, params ? new URLSearchParams(params) : undefined, dialog().dataset.error))
      .then(() => reload(root))
      .catch((error) => showMessage(error, root));
  };

  const renderResults = (root, tasks) => {
    const { el } = window.PiBoard.render;
    const items = tasks.map((task) => el('li', {}, [
      el('span', { text: `#${task.id} ${task.subject} (${[task.team, task.iteration].join(', ')})` }),
      ...['predecessor', 'successor'].map((direction) => el('button', {
        class: 'pi-deps__add', text: dialog().dataset[`${direction}Label`], attrs: { type: 'button' },
        data: { otherId: task.id, direction }
      }))
    ]));
    root.querySelector('.pi-deps__results').replaceChildren(...(items.length ? items : [el('li', { text: dialog().dataset.none })]));
  };

  const search = (box) => {
    const root = box.closest('.pi-deps');
    window.PiBoard.http.hideMessage(messageBox(root));
    if (!box.value.trim()) { find(null); root.querySelector('.pi-deps__results').replaceChildren(); return; }
    const url = new URL(root.dataset.searchUrl, window.location.href);
    url.searchParams.set('pi', board().dataset.pi);
    url.searchParams.set('q', box.value);
    url.searchParams.set('exclude', root.dataset.cardId);
    find(url, dialog().dataset.searchError, (tasks) => renderResults(root, tasks), (error) => showMessage(error, root));
  };

  document.addEventListener('input', (e) => {
    if (!e.target.matches?.('.pi-deps__query')) { return; }
    const box = e.target;
    clearTimeout(timer);
    timer = setTimeout(() => search(box), 250);
  });

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    const open = e.target.closest('.pi-card__deps');
    if (open && dialog()) {
      load(open.dataset.dependenciesUrl).then(() => {
        if (!dialog().open) { dialog().showModal(); }
      }).catch((error) => window.PiBoard.http.boardMessage(error));
      return;
    }
    const add = e.target.closest('.pi-deps__add');
    if (add) {
      const root = add.closest('.pi-deps');
      change('POST', root.dataset.addUrl, { other_id: add.dataset.otherId, direction: add.dataset.direction }, root);
      return;
    }
    const remove = e.target.closest('.pi-deps__remove');
    if (remove) { change('DELETE', remove.dataset.removeUrl, undefined, remove.closest('.pi-deps')); return; }
    if (e.target.closest('.pi-deps-close') && dialog()) { dialog().close(); }
  });
})();
