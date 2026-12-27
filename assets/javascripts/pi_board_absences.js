// Absences in the people view: a new absence of a person from the
// lane's button, or other dates for an existing one from its bar, saved as a
// Redmine issue through the board's write path.
(() => {
  'use strict';

  let target = null; // { url, method, lockVersion, userId } of the absence the dialog saves

  const dialog = () => document.getElementById('pi-board-absence');
  const form = () => dialog().querySelector('.pi-absence-form');

  const showMessage = (text) => window.PiBoard.http.showMessage(form().querySelector('.pi-absence-form__message'), text);

  // Opens the dialog for a new absence of a person (the lane's button) or for
  // the dates of an existing one (its bar).
  const open = (source) => {
    const data = source.dataset;
    const existing = Boolean(data.updateUrl);
    target = existing ? { url: data.updateUrl, method: 'PATCH', lockVersion: data.lockVersion }
                      : { url: dialog().dataset.createUrl, method: 'POST', userId: data.userId };
    // A function as the replacement: a name may hold "$&" or "$'", which replace would expand.
    form().querySelector('.pi-absence-form__title').textContent = dialog().dataset.title.replace('%{name}', () => data.name);
    form().elements.start_date.value = data.startDate || '';
    form().elements.due_date.value = data.dueDate || '';
    form().querySelector('.pi-absence-form__message').hidden = true;
    const link = form().querySelector('.pi-absence-form__issue');
    link.hidden = !existing;
    if (existing) { link.href = data.issueUrl; }
    if (!dialog().open) { dialog().showModal(); }
  };

  const save = () => {
    const body = new URLSearchParams({ start_date: form().elements.start_date.value, due_date: form().elements.due_date.value });
    if (target.userId) { body.set('user_id', target.userId); }
    if (target.lockVersion) { body.set('lock_version', target.lockVersion); }
    if (window.PiBoard.saving('absence')) { return; } // pressed twice
    const { method, url } = target;
    // The board's own refresh draws the bar and the new capacities.
    window.PiBoard.save('absence', () => window.PiBoard.http.send(method, url, body, dialog().dataset.error))
      .then(() => dialog().close())
      .catch((error) => showMessage(error.message));
  };

  document.addEventListener('click', (e) => {
    if (!e.target.closest || !dialog()) { return; }
    const source = e.target.closest('.pi-lane__absence, .pi-absence[data-update-url]');
    if (source) { open(source); return; }
    if (e.target.closest('.pi-absence-close')) { dialog().close(); }
  });

  document.addEventListener('submit', (e) => {
    if (e.target.matches?.('.pi-absence-form')) {
      e.preventDefault();
      save();
    }
  });
})();
