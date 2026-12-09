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
  const load = (url) => {
    currentUrl = url;
    return window.PiBoard.http.html(url, dialog().dataset.error).then((html) => { content().innerHTML = html; });
  };

  // root: the dependencies a change was made in, in the dialog or in the Task tab of the side panel.
  const showMessage = (text, root = content()) => {
    const box = root.querySelector('.pi-deps__message') || root.parentElement?.querySelector('.pi-deps__message');
    if (!box) { return; }
    box.textContent = text;
    box.hidden = false;
  };

  // The dependencies of a card as the server sends them (the URL pattern comes with the board's data).
  const urlOf = (cardId) => {
    const data = window.PiBoard.grid.data();
    return data.urls.dependencies.replace(data.urls.id, String(cardId));
  };

  // A change is shown where it was made: the dialog loads its card again, the Task tab swaps its list.
  const reload = (root) => {
    if (!root || dialog().contains(root)) { return load(currentUrl); }
    return window.PiBoard.http.html(urlOf(root.dataset.cardId), dialog().dataset.error).then((html) => {
      const fresh = document.createElement('div');
      fresh.innerHTML = html;
      const list = fresh.querySelector('.pi-deps');
      if (list) { root.replaceWith(list); }
    });
  };

  // The board's own refresh picks up the new badges (the change stamp covers relations).
  const refreshBoard = () => document.querySelector('.pi-board-refresh')?.click();

  const change = (method, url, params, root) =>
    window.PiBoard.http.send(method, url, params ? new URLSearchParams(params) : undefined, dialog().dataset.error)
      .then(() => reload(root))
      .then(refreshBoard)
      .catch((error) => showMessage(error.message, root));

  const renderResults = (root, tasks) => {
    const list = root.querySelector('.pi-deps__results');
    list.textContent = '';
    tasks.forEach((task) => {
      const item = document.createElement('li');
      const label = document.createElement('span');
      label.textContent = `#${task.id} ${task.subject} (${[task.team, task.iteration].join(', ')})`;
      item.appendChild(label);
      ['predecessor', 'successor'].forEach((direction) => {
        const button = document.createElement('button');
        button.type = 'button';
        button.className = 'pi-deps__add';
        button.dataset.otherId = task.id;
        button.dataset.direction = direction;
        button.textContent = dialog().dataset[`${direction}Label`];
        item.appendChild(button);
      });
      list.appendChild(item);
    });
  };

  const search = (box) => {
    const root = box.closest('.pi-deps');
    const url = new URL(root.dataset.searchUrl, window.location.href);
    url.searchParams.set('pi', board().dataset.pi);
    url.searchParams.set('q', box.value);
    url.searchParams.set('exclude', root.dataset.cardId);
    find(url, [], (tasks) => renderResults(root, tasks));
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
      }).catch((error) => {
        const message = document.querySelector('.pi-board-message');
        if (message) { message.textContent = error.message; message.hidden = false; }
      });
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
