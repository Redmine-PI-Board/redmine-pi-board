// The features panel sorted, grouped and filtered: by rank, project or priority, grouped by
// project, narrowed by words, project, priority and how far a feature is planned. The panel is drawn anew with
// every refresh of the board; pi_board_side.js calls apply() afterwards. The choices are kept per project.
(() => {
  'use strict';

  const KEY = 'piBoardFeatureView';
  const ids = { sort: 'pi-features-sort', group: 'pi-features-group', project: 'pi-features-project',
    priority: 'pi-features-priority', planned: 'pi-features-planned' };
  const $ = (id) => document.getElementById(id);
  const store = () => window.PiBoard.layout.store;

  // A stored choice that is no JSON (written by hand, cut off) counts as none.
  const load = () => {
    try { return JSON.parse(store().read(KEY) || '{}'); } catch { return {}; }
  };
  const current = () => ({ sort: $(ids.sort)?.value || 'rank', group: Boolean($(ids.group)?.checked),
    project: $(ids.project)?.value || '', priority: $(ids.priority)?.value || '', planned: $(ids.planned)?.value || '' });

  // The options of a select from the features, keeping the chosen one; a choice that no feature has any more
  // stays as an option, so the list does not silently show everything. entries: [value, text, order key]; without
  // a key the options are in the order of their texts.
  const fill = (select, entries, chosen) => {
    if (!select) { return; }
    const first = select.options[0];
    const unique = [...new Map(entries.map(([value, text, key]) => [value, { text, key }])).entries()];
    const options = unique.sort(([, a], [, b]) => (a.key === b.key ? a.text.localeCompare(b.text) : (a.key < b.key ? -1 : 1)))
      .map(([value, { text }]) => new Option(text, value));
    if (chosen && !options.some((option) => option.value === chosen)) { options.push(new Option(chosen, chosen)); }
    select.replaceChildren(first, ...options);
    select.value = chosen;
  };

  // A feature without a priority has its own filter value, apart from '' (all priorities).
  const NO_PRIORITY = '-';
  const priorityOf = (item) => item.dataset.priority || NO_PRIORITY;
  const priorityKey = (item) => Number.parseFloat(item.dataset.priorityKey);

  const compare = (sort) => (a, b) => {
    const rank = Number(a.dataset.rankIndex) - Number(b.dataset.rankIndex);
    if (sort === 'project') { return a.dataset.project.localeCompare(b.dataset.project) || rank; }
    if (sort === 'priority') {
      const ka = priorityKey(a); const kb = priorityKey(b);
      return (ka === kb ? 0 : (ka < kb ? -1 : 1)) || rank;
    }
    return rank;
  };

  let state = { sort: 'rank', group: false, project: '', priority: '', planned: '' };

  const apply = (choice = state) => {
    const list = document.querySelector('#pi-board-features .pi-features');
    if (!list) { return; }
    list.querySelectorAll('.pi-features__group').forEach((head) => head.remove());
    const items = [...list.querySelectorAll('.pi-feature')];
    // The server lists the features in rank order; the first position seen is the rank.
    items.forEach((item, index) => { if (!item.dataset.rankIndex) { item.dataset.rankIndex = String(index); } });
    const none = $(ids.priority)?.dataset.none || '';
    fill($(ids.project), items.map((item) => [item.dataset.projectId, item.dataset.project, 0]), choice.project);
    // In the order of the priorities, highest first, the features without one last.
    fill($(ids.priority), items.map((item) => [priorityOf(item), item.dataset.priority || none, priorityKey(item)]), choice.priority);

    const input = $('pi-side-feature-filter');
    const words = input ? input.value.trim().toLowerCase().split(/\s+/).filter(Boolean) : [];
    items.forEach((item) => {
      // Number, PI and subject; not the texts of the buttons ("Break down", the menu).
      const text = ['.pi-feature__head', '.pi-feature__select']
        .map((part) => item.querySelector(part)?.textContent || '').join(' ').toLowerCase();
      item.hidden = !words.every((word) => text.includes(word)) ||
        (choice.project !== '' && item.dataset.projectId !== choice.project) ||
        (choice.priority !== '' && priorityOf(item) !== choice.priority) ||
        (choice.planned !== '' && item.dataset.planned !== choice.planned);
    });

    const order = compare(choice.sort);
    const sorted = items.sort(choice.group ? (a, b) => a.dataset.project.localeCompare(b.dataset.project) || order(a, b) : order);
    const nodes = [];
    sorted.forEach((item, index) => {
      if (choice.group && (index === 0 || sorted[index - 1].dataset.project !== item.dataset.project)) {
        const shown = sorted.some((other) => !other.hidden && other.dataset.project === item.dataset.project);
        const head = document.createElement('li');
        head.className = 'pi-features__group';
        head.setAttribute('role', 'presentation');
        head.textContent = item.dataset.project;
        head.hidden = !shown;
        nodes.push(head);
      }
      nodes.push(item);
    });
    list.replaceChildren(...nodes);
  };

  // The choices of the last visit; project and priority are set once the panel has its features.
  const restore = () => {
    state = { ...state, ...load() };
    if ($(ids.sort)) { $(ids.sort).value = state.sort; }
    if ($(ids.group)) { $(ids.group).checked = state.group; }
    if ($(ids.planned)) { $(ids.planned).value = state.planned; }
  };

  window.PiBoard = Object.assign(window.PiBoard || {}, { featureView: { apply: () => apply() } });

  document.addEventListener('DOMContentLoaded', () => { restore(); apply(); });

  document.addEventListener('change', (e) => {
    if (!Object.values(ids).includes(e.target.id)) { return; }
    state = current();
    store().write(KEY, JSON.stringify(state));
    apply();
  });
})();
