// PI-Features of a PI (PB-402): adding an existing one to the PI, creating a
// new one in it, and taking one out, each as an ordinary issue change.
(() => {
  'use strict';

  let searchTimer = null;
  let lastTerm = '';

  const refreshBoard = () => document.querySelector('.pi-board-refresh')?.click();

  const show = (box, text) => {
    if (box) { box.textContent = text; box.hidden = false; }
  };

  const addDialog = () => document.getElementById('pi-board-add-feature');
  const newDialog = () => document.getElementById('pi-board-new-feature');

  const renderResults = (dialog, features) => {
    const list = dialog.querySelector('.pi-add-feature__results');
    list.textContent = '';
    if (features.length === 0) {
      const none = document.createElement('li');
      none.textContent = dialog.dataset.none;
      list.appendChild(none);
      return;
    }
    features.forEach((feature) => {
      const item = document.createElement('li');
      item.appendChild(document.createTextNode(`#${feature.id} ${feature.subject} (${feature.project}, ${feature.pi}) `));
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'pi-add-feature__add';
      button.textContent = dialog.dataset.addLabel;
      button.dataset.id = feature.id;
      button.dataset.lockVersion = feature.lock_version;
      item.appendChild(button);
      list.appendChild(item);
    });
  };

  const search = (dialog) => {
    const term = dialog.querySelector('.pi-add-feature__query').value.trim();
    lastTerm = term;
    if (!term) { dialog.querySelector('.pi-add-feature__results').textContent = ''; return; }
    const url = new URL(dialog.dataset.searchUrl, window.location.origin);
    url.searchParams.set('q', term);
    window.PiBoard.http.json(url, null).then((features) => {
      if (features === null) { show(dialog.querySelector('.pi-add-feature__message'), dialog.dataset.error); return; }
      if (term === lastTerm) { renderResults(dialog, features); }
    });
  };

  const openAdd = () => {
    const dialog = addDialog();
    if (!dialog) { return; }
    dialog.querySelector('.pi-add-feature__query').value = '';
    dialog.querySelector('.pi-add-feature__results').textContent = '';
    dialog.querySelector('.pi-add-feature__message').hidden = true;
    dialog.showModal();
    dialog.querySelector('.pi-add-feature__query').focus();
  };

  const openNew = () => {
    const dialog = newDialog();
    if (!dialog) { return; }
    dialog.querySelector('.pi-new-feature__message').hidden = true;
    dialog.showModal();
    dialog.querySelector('[name=subject]').focus();
  };

  const addFeature = (button) => {
    const dialog = addDialog();
    const url = dialog.dataset.addUrl.replace('__ID__', button.dataset.id);
    window.PiBoard.http.send('POST', url, new URLSearchParams({ lock_version: button.dataset.lockVersion }), dialog.dataset.error)
      .then(() => {
        dialog.close();
        refreshBoard();
      })
      .catch((error) => show(dialog.querySelector('.pi-add-feature__message'), error.message));
  };

  const removeFeature = (button) => {
    if (!window.confirm(button.dataset.confirmText)) { return; }
    window.PiBoard.http.send('DELETE', button.dataset.removeUrl, undefined, button.dataset.error)
      .then(refreshBoard)
      .catch((error) => show(document.querySelector('.pi-board-message'), error.message));
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest) { return; }
    if (e.target.closest('.pi-backlog__add-feature')) { openAdd(); return; }
    if (e.target.closest('.pi-backlog__new-feature')) { openNew(); return; }
    const add = e.target.closest('.pi-add-feature__add');
    if (add) { addFeature(add); return; }
    const remove = e.target.closest('.pi-feature__remove');
    if (remove) { removeFeature(remove); return; }
    e.target.closest('.pi-dialog__close')?.closest('dialog')?.close();
  });

  // The features of the Features tab get a menu with "Remove from PI" (PB-406, PB-402). It is built from the
  // backlog's data, which brings the permission, the URL and the confirmation of each feature with every refresh.
  const syncMenus = (data) => {
    const groups = data.backlog ? data.backlog.groups : [];
    const removes = new Map(groups.filter((group) => group.feature && group.feature.remove)
      .map((group) => [String(group.feature.id), group.feature.remove]));
    document.querySelectorAll('#pi-board-features .pi-feature').forEach((item) => {
      const remove = removes.get(item.dataset.featureId);
      let menu = item.querySelector('.pi-feature__menu');
      if (!remove) { menu?.remove(); return; }
      if (!menu) {
        menu = document.createElement('details');
        menu.className = 'pi-feature__menu';
        const summary = document.createElement('summary');
        summary.textContent = '⋯';
        summary.title = data.texts.feature_menu;
        summary.setAttribute('aria-label', data.texts.feature_menu);
        const entry = document.createElement('button');
        entry.type = 'button';
        entry.className = 'pi-feature__remove';
        entry.textContent = data.texts.remove_feature;
        entry.dataset.error = data.texts.move_failed;
        menu.append(summary, entry);
        item.appendChild(menu);
      }
      const button = menu.querySelector('.pi-feature__remove');
      button.dataset.removeUrl = remove.url;
      button.dataset.confirmText = remove.confirm;
    });
  };

  // The panels are replaced by their own scripts first; this runs after the whole event.
  document.addEventListener('pi-board:rendered', (e) => {
    Promise.resolve().then(() => syncMenus(e.detail.data));
  });

  document.addEventListener('input', (e) => {
    if (!e.target.matches?.('.pi-add-feature__query')) { return; }
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => search(addDialog()), 250);
  });

  document.addEventListener('submit', (e) => {
    if (!e.target.matches?.('.pi-new-feature__form')) { return; }
    e.preventDefault();
    const dialog = newDialog();
    const form = e.target;
    window.PiBoard.http.send('POST', dialog.dataset.createUrl, new URLSearchParams(new FormData(form)), dialog.dataset.error)
      .then(() => {
        form.reset();
        dialog.close();
        refreshBoard();
      })
      .catch((error) => show(dialog.querySelector('.pi-new-feature__message'), error.message));
  });
})();
