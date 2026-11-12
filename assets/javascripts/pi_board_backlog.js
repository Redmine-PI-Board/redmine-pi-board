(function () {
  'use strict';
  var dragged = null;   // the feature group being dragged
  var origin = null;

  function board() { return document.getElementById('pi-board'); }

  function showMessage(text) {
    var box = document.querySelector('.pi-board-message');
    if (box) { box.textContent = text; box.hidden = false; }
  }

  function hideMessage() {
    var box = document.querySelector('.pi-board-message');
    if (box) { box.hidden = true; }
  }

  function features(section) {
    return Array.prototype.filter.call(
      section.querySelectorAll('.pi-backlog__feature[data-feature-id]'),
      function (group) { return group !== dragged; });
  }

  // The feature the dragged one would be put before at this height, or null for the end.
  function groupAfter(section, y) {
    var list = features(section);
    for (var i = 0; i < list.length; i += 1) {
      var box = list[i].getBoundingClientRect();
      if (y < box.top + box.height / 2) { return list[i]; }
    }
    return null;
  }

  function following(group) {
    var next = group.nextElementSibling;
    while (next && !next.matches('.pi-backlog__feature[data-feature-id]')) { next = next.nextElementSibling; }
    return next;
  }

  function clearMarks() {
    document.querySelectorAll('.pi-backlog__feature--drop-before').forEach(function (g) {
      g.classList.remove('pi-backlog__feature--drop-before');
    });
  }

  // The group goes before next; at the end it goes before the group of the tasks
  // without a feature, which stays last.
  function place(section, group, next) {
    section.insertBefore(group, next || section.querySelector('.pi-backlog__feature--none'));
  }

  function revert(group, from) {
    var next = from.next && from.next.parentNode === from.parent ? from.next : null;
    from.parent.insertBefore(group, next);
  }

  function persist(group, from, next) {
    var token = document.querySelector('meta[name="csrf-token"]');
    var body = new URLSearchParams();
    body.set('pi', board().dataset.pi);
    body.set('after_id', next ? next.dataset.featureId : '');
    body.set('lock_version', group.dataset.lockVersion);
    group.classList.add('pi-backlog__feature--saving');
    fetch(group.dataset.rankUrl, {
      method: 'PATCH',
      credentials: 'same-origin',
      headers: {
        'Accept': 'application/json',
        'X-CSRF-Token': token ? token.content : '',
        'X-Requested-With': 'XMLHttpRequest'
      },
      body: body
    }).then(function (response) {
      var type = response.headers.get('Content-Type') || '';
      if (type.indexOf('application/json') === -1) { throw new Error(''); }
      return response.json().then(function (data) {
        if (!response.ok) { throw new Error((data.errors || []).join(' ')); }
      });
    }).then(function () {
      hideMessage();
    }).catch(function (err) {
      revert(group, from);
      showMessage(err.message || board().dataset.moveError);
    }).finally(function () {
      group.classList.remove('pi-backlog__feature--saving');
      // The new ranks and lock versions come with the refreshed grid.
      var refresh = document.querySelector('.pi-board-refresh');
      if (refresh) { refresh.click(); }
    });
  }

  document.addEventListener('dragstart', function (e) {
    var head = e.target.closest && e.target.closest('.pi-backlog__head[draggable="true"]');
    if (!head) { return; }
    var group = head.closest('.pi-backlog__feature');
    if (!group || !group.dataset.rankUrl) { return; }
    dragged = group;
    origin = { parent: group.parentNode, next: group.nextSibling };
    group.classList.add('pi-backlog__feature--dragging');
    e.dataTransfer.effectAllowed = 'move';
    e.dataTransfer.setData('text/plain', group.dataset.featureId);
  });

  document.addEventListener('dragend', function () {
    if (dragged) { dragged.classList.remove('pi-backlog__feature--dragging'); }
    dragged = null;
    origin = null;
    clearMarks();
  });

  document.addEventListener('dragover', function (e) {
    var section = dragged && e.target.closest && e.target.closest('.pi-backlog');
    if (!section) { return; }
    e.preventDefault();
    clearMarks();
    var next = groupAfter(section, e.clientY);
    if (next) { next.classList.add('pi-backlog__feature--drop-before'); }
  });

  document.addEventListener('drop', function (e) {
    var section = dragged && e.target.closest && e.target.closest('.pi-backlog');
    if (!section) { return; }
    e.preventDefault();
    clearMarks();
    var group = dragged;
    var from = origin;
    var next = groupAfter(section, e.clientY);
    if (next === following(group)) { return; }
    place(section, group, next);
    persist(group, from, next);
  });
})();
