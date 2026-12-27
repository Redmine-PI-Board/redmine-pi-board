// The breakdown of a PI-Feature: its tasks with their
// sums, a form to add tasks typed as name and days, and lists to give a task a
// person or an iteration. The dialog follows the board's refresh.
(() => {
  'use strict';

  let busy = false;

  const http = () => window.PiBoard.http;
  const dialog = () => document.getElementById('pi-board-breakdown');
  const content = () => dialog().querySelector('.pi-breakdown-content');
  const breakdown = () => content().querySelector('.pi-breakdown');
  const messageBox = () => content().querySelector('.pi-breakdown__message');

  const showMessage = (text, fullFormUrl) => {
    http().showMessage(messageBox(), text, { url: fullFormUrl, label: dialog().dataset.fullFormLabel });
  };

  const hideMessage = () => {
    const box = messageBox();
    if (box) { box.hidden = true; }
  };


  // Replaces only the live part (the feature, its tasks and the sums), so what
  // someone is typing in the form stays; and only when it changed, so an open list stays open.
  // The list that had the focus has it again afterwards.
  const refreshLive = () => {
    const current = breakdown();
    if (!current) { return Promise.resolve(); }
    return http().html(current.dataset.breakdownUrl, dialog().dataset.error).then((html) => {
      const fresh = new DOMParser().parseFromString(html, 'text/html').querySelector('.pi-breakdown__live');
      const live = current.querySelector('.pi-breakdown__live');
      if (!fresh || !live || fresh.innerHTML === live.innerHTML) { return; }
      const focused = live.contains(document.activeElement) ? document.activeElement.id : '';
      live.innerHTML = fresh.innerHTML;
      if (focused) { document.getElementById(focused)?.focus(); }
    }).catch(() => {});
  };

  const open = (url) => http().html(url, dialog().dataset.error).then((html) => {
    content().innerHTML = html;
    if (!dialog().open) { dialog().showModal(); }
    content().querySelector('.pi-breakdown__name')?.focus();
  }).catch((error) => http().boardMessage(error.message));

  // The type, the name and the estimate are separate fields: the estimate is not read
  // from the name. After a task is added, the name and the estimate are empty and the focus is in
  // the name; the type stays for the next task.
  const submit = (form) => {
    const name = form.querySelector('.pi-breakdown__name');
    const days = form.querySelector('.pi-breakdown__days');
    const tracker = form.querySelector('.pi-breakdown__tracker');
    const subject = name.value.trim();
    const estimate = days.value.trim();
    if (busy || (!subject && !estimate)) { return; }
    const body = new URLSearchParams({ subject, days: estimate });
    if (tracker) { body.set('tracker_id', tracker.value); }
    busy = true;
    let added = false;
    const { featureId, createUrl } = breakdown().dataset;
    window.PiBoard.save(`feature-${featureId}`, () => http().send('POST', createUrl, body, dialog().dataset.error)).then(() => {
      added = true;
      name.value = '';
      days.value = '';
      hideMessage();
      busy = false;
      return refreshLive();
    }).catch((error) => showMessage(error.message, error.data?.full_form_url)).finally(() => {
      busy = false;
      if (added) { name.focus(); }
    });
  };

  // A task of the breakdown is given a person or an iteration from where the user is. It
  // sends the request of a drop on a lane (the same move address, the same checks and the same
  // protection against overwriting), with the person's team. The lists are set back on a refusal.
  const assignChanged = (select) => {
    const row = select.closest('tr');
    const otherKind = select.dataset.kind === 'assignee' ? 'iteration' : 'assignee';
    const other = row.querySelector(`.pi-breakdown__assign[data-kind="${otherKind}"]`);
    const assignee = select.dataset.kind === 'assignee' ? select : other;
    const iteration = select.dataset.kind === 'iteration' ? select : other;
    const teams = assignee?.dataset.teams ? JSON.parse(assignee.dataset.teams) : {};
    // The person's team, or the task's own if the person has none or nobody is chosen: an empty team
    // would clear the task's team.
    const team = assignee?.value ? teams[assignee.value] : '';
    const body = new URLSearchParams({
      pi: select.dataset.pi,
      lock_version: select.dataset.lockVersion,
      assignee_id: assignee ? assignee.value : '',
      team_id: team || assignee?.dataset.currentTeam || '',
      iteration_id: iteration ? iteration.value : ''
    });
    if (busy) { return; }
    busy = true;
    const { issueId, moveUrl } = select.dataset;
    window.PiBoard.save(`task-${issueId}`, () => http().send('PATCH', moveUrl, body, dialog().dataset.error))
      .then(hideMessage)
      .catch((error) => showMessage(error.message))
      .finally(() => {
        busy = false;
        refreshLive();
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
    if (e.target.matches?.('.pi-breakdown__assign')) { assignChanged(e.target); }
  });

  // Others add tasks too: the open dialog follows the board, which is drawn again
  // after every change it hears of (its refresh interval or a live update).
  document.addEventListener('pi-board:rendered', () => {
    if (dialog()?.open && !busy) { refreshLive(); }
  });
})();
