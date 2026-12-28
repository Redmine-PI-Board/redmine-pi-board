// PI-Features of a PI: adding an existing one to the PI, creating a
// new one in it, and taking one out, each as an ordinary issue change.
(() => {
  'use strict';

  let searchTimer = null;
  const find = window.PiBoard.http.latest();

  const show = (box, what) => window.PiBoard.http.showMessage(box, what);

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
    const message = dialog.querySelector('.pi-add-feature__message');
    window.PiBoard.http.hideMessage(message);
    if (!term) {
      find(null);
      dialog.querySelector('.pi-add-feature__results').textContent = '';
      return;
    }
    const url = new URL(dialog.dataset.searchUrl, window.location.origin);
    url.searchParams.set('q', term);
    find(url, dialog.dataset.searchError, (features) => renderResults(dialog, features), (error) => show(message, error));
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
      .catch((error) => show(dialog.querySelector('.pi-add-feature__message'), error));
  };

  // The user is asked first; the tasks of the feature that are planned in an iteration of the PI are listed.
  const removeConfirm = (feature, data) => {
    const places = window.PiBoard.grid.places();
    const planned = feature.task_ids.filter((id) => places.has(id))
      .map((id) => `#${id} ${data.cards[id].subject} (${data.columns[places.get(id).column].name})`);
    const text = data.texts.remove_confirm.replace(/%\{(id|subject)\}/g, (_, name) => feature[name]);
    return planned.length ? `${text}\n\n${data.texts.remove_tasks}\n${planned.join('\n')}` : text;
  };

  const removeFeature = (button) => {
    const { grid, http, render, save } = window.PiBoard;
    const data = grid.data();
    const feature = data.features[button.closest('.pi-feature').dataset.featureId];
    if (!window.confirm(removeConfirm(feature, data))) { return; }
    const key = `feature-${feature.id}`;
    const url = new URL(render.urlOf(data, 'feature_pi', feature.id), window.location.href);
    url.searchParams.set('lock_version', feature.lock_version);
    save(key, () => http.send('DELETE', url, undefined, data.texts.feature_pi_failed))
      .catch((error) => http.boardMessage(error, key));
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
      .catch((error) => show(dialog.querySelector('.pi-new-feature__message'), error));
  });
})();
