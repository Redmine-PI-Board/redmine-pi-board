// PI-Features of a PI: adding an existing one to the PI, creating a
// new one in it, and taking one out, each as an ordinary issue change.
(() => {
  'use strict';

  let searchTimer = null;
  const find = window.PiBoard.http.latest();


  const show = (box, text) => window.PiBoard.http.showMessage(box, text);

  const addDialog = () => document.getElementById('pi-board-add-feature');
  const newDialog = () => document.getElementById('pi-board-new-feature');

  const renderResults = (dialog, features) => {
    const { el } = window.PiBoard.render;
    const items = features.map((feature) => el('li', {}, [
      `#${feature.id} ${feature.subject} (${feature.project}, ${feature.pi}) `,
      el('button', { class: 'pi-add-feature__add', text: dialog.dataset.addLabel, attrs: { type: 'button' },
                     data: { id: feature.id, lockVersion: feature.lock_version } })
    ]));
    dialog.querySelector('.pi-add-feature__results')
      .replaceChildren(...(items.length ? items : [el('li', { text: dialog.dataset.none })]));
  };

  const search = (dialog) => {
    const term = dialog.querySelector('.pi-add-feature__query').value.trim();
    if (!term) {
      find(null);
      dialog.querySelector('.pi-add-feature__results').textContent = '';
      return;
    }
    const url = new URL(dialog.dataset.searchUrl, window.location.origin);
    url.searchParams.set('q', term);
    find(url, null, (features) => {
      if (features === null) { show(dialog.querySelector('.pi-add-feature__message'), dialog.dataset.error); return; }
      renderResults(dialog, features);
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
    window.PiBoard.save(`feature-${button.dataset.id}`, () =>
      window.PiBoard.http.send('POST', url, new URLSearchParams({ lock_version: button.dataset.lockVersion }), dialog.dataset.error))
      .then(() => dialog.close())
      .catch((error) => show(dialog.querySelector('.pi-add-feature__message'), error.message));
  };

  const removeFeature = (button) => {
    if (!window.confirm(button.dataset.confirmText)) { return; }
    const { http, save } = window.PiBoard;
    const key = `feature-${button.closest('.pi-feature').dataset.featureId}`;
    save(key, () => http.send('DELETE', button.dataset.removeUrl, undefined, button.dataset.error))
      .catch((error) => http.boardMessage(error.message, key));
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

  // The features of the Features tab get a menu with "Remove from PI". It is built from the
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
        entry.dataset.error = data.texts.feature_pi_failed;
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
    queueMicrotask(() => syncMenus(e.detail.data));
  });

  document.addEventListener('input', (e) => {
    if (!e.target.matches?.('.pi-add-feature__query')) { return; }
    clearTimeout(searchTimer);
    searchTimer = setTimeout(() => search(addDialog()), 250);
  });

  document.addEventListener('submit', (e) => {
    if (!e.target.matches?.('.pi-new-feature__form')) { return; }
    e.preventDefault();
    const { http, save, saving } = window.PiBoard;
    if (saving('new-feature')) { return; } // pressed twice
    const dialog = newDialog();
    const form = e.target;
    save('new-feature', () => http.send('POST', dialog.dataset.createUrl, new URLSearchParams(new FormData(form)), dialog.dataset.error))
      .then(() => {
        form.reset();
        dialog.close();
      })
      .catch((error) => show(dialog.querySelector('.pi-new-feature__message'), error.message));
  });
})();
