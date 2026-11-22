// The PI backlog (PB-404): dragging a PI-Feature to another place saves its
// rank as an ordinary issue change; the board's refresh then brings the order.
(() => {
  'use strict';

  let dragged = null; // the feature group being dragged
  let origin = null;

  const board = () => document.getElementById('pi-board');

  const showMessage = (text) => {
    const box = document.querySelector('.pi-board-message');
    if (box) { box.textContent = text; box.hidden = false; }
  };

  const hideMessage = () => {
    const box = document.querySelector('.pi-board-message');
    if (box) { box.hidden = true; }
  };

  const features = (section) =>
    [...section.querySelectorAll('.pi-backlog__feature[data-feature-id]')].filter((group) => group !== dragged);

  // The feature the dragged one would be put before at this height, or null for the end.
  const groupAfter = (section, y) =>
    features(section).find((group) => {
      const box = group.getBoundingClientRect();
      return y < box.top + box.height / 2;
    }) || null;

  const following = (group) => {
    let next = group.nextElementSibling;
    while (next && !next.matches('.pi-backlog__feature[data-feature-id]')) { next = next.nextElementSibling; }
    return next;
  };

  const clearMarks = () => {
    document.querySelectorAll('.pi-backlog__feature--drop-before').forEach((group) => {
      group.classList.remove('pi-backlog__feature--drop-before');
    });
  };

  // The group goes before next; at the end it goes before the group of the tasks
  // without a feature, which stays last.
  const place = (section, group, next) => {
    section.insertBefore(group, next || section.querySelector('.pi-backlog__feature--none'));
  };

  const revert = (group, from) => {
    const next = from.next && from.next.parentNode === from.parent ? from.next : null;
    from.parent.insertBefore(group, next);
  };

  const persist = (group, from, next) => {
    const body = new URLSearchParams({
      pi: board().dataset.pi, after_id: next ? next.dataset.featureId : '', lock_version: group.dataset.lockVersion
    });
    group.classList.add('pi-backlog__feature--saving');
    window.PiBoard.http.send('PATCH', group.dataset.rankUrl, body, board().dataset.moveError)
      .then(hideMessage)
      .catch((error) => {
        revert(group, from);
        showMessage(error.message);
      })
      .finally(() => {
        group.classList.remove('pi-backlog__feature--saving');
        // The new ranks and lock versions come with the refreshed grid.
        document.querySelector('.pi-board-refresh')?.click();
      });
  };

  document.addEventListener('dragstart', (e) => {
    const head = e.target.closest?.('.pi-backlog__head[draggable="true"]');
    if (!head) { return; }
    const group = head.closest('.pi-backlog__feature');
    if (!group?.dataset.rankUrl) { return; }
    dragged = group;
    origin = { parent: group.parentNode, next: group.nextSibling };
    group.classList.add('pi-backlog__feature--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', group.dataset.featureId);
  });

  document.addEventListener('dragend', () => {
    dragged?.classList.remove('pi-backlog__feature--dragging');
    dragged = null;
    origin = null;
    clearMarks();
  });

  document.addEventListener('dragover', (e) => {
    const section = dragged && e.target.closest?.('.pi-backlog');
    if (!section) { return; }
    e.preventDefault();
    clearMarks();
    groupAfter(section, e.clientY)?.classList.add('pi-backlog__feature--drop-before');
  });

  document.addEventListener('drop', (e) => {
    const section = dragged && e.target.closest?.('.pi-backlog');
    if (!section) { return; }
    e.preventDefault();
    clearMarks();
    const group = dragged;
    const from = origin;
    const next = groupAfter(section, e.clientY);
    if (next === following(group)) { return; }
    place(section, group, next);
    persist(group, from, next);
  });
})();
