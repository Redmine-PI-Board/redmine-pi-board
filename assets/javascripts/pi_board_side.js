// The side panel (PB-220): one area beside the board with a tab for each panel (features, unplanned, plan check).
// It can be closed; the board then gets the full width. The tab and the state are remembered.
(() => {
  'use strict';

  const TAB_KEY = 'piBoardSideTab';
  const OPEN_KEY = 'piBoardSideOpen';
  // Without a choice of the user, the panel starts open only where the board keeps room beside it (PB-220).
  const WIDE = 1700;

  let wanted = null; // the tab the user chose; the first one shown if it is not there

  // Kept per project, like the board's other choices (pi_board_layout.js).
  const scoped = (key) => (window.PiBoard.layout ? window.PiBoard.layout.projectKey(key) : key);

  // The storage may be blocked; the panel then simply starts on its first tab.
  const read = (key) => {
    try { return window.localStorage.getItem(scoped(key)); } catch (error) { return error && null; }
  };
  const write = (key, value) => {
    try { window.localStorage.setItem(scoped(key), value); } catch (error) { return error; }
    return value;
  };

  const allTabs = () => [...document.querySelectorAll('#pi-board-side [role="tab"]')];
  const shownTabs = () => allTabs().filter((tab) => !tab.hidden);

  const apply = () => {
    const shown = shownTabs();
    if (shown.length === 0) { return; }
    const current = shown.find((tab) => tab.dataset.tab === wanted) || shown[0];
    allTabs().forEach((tab) => {
      const on = tab === current;
      tab.setAttribute('aria-selected', on ? 'true' : 'false');
      tab.tabIndex = on ? 0 : -1;
    });
    document.querySelectorAll('#pi-board-side .pi-side__body').forEach((body) => {
      body.hidden = body.dataset.tab !== current.dataset.tab;
    });
  };

  const select = (name) => {
    wanted = name;
    if (name !== 'task') { write(TAB_KEY, name); }
    apply();
  };

  const isOpen = () => !document.querySelector('.pi-board-layout')?.classList.contains('pi-board-layout--side-closed');

  const setOpen = (open, remember = true) => {
    document.querySelector('.pi-board-layout')?.classList.toggle('pi-board-layout--side-closed', !open);
    document.querySelector('.pi-side-open')?.setAttribute('aria-pressed', open ? 'true' : 'false');
    if (remember) { write(OPEN_KEY, open ? '1' : '0'); }
    window.PiBoard.layout?.refresh();
  };

  // The PI backlog is drawn into the board; it lives in the Unplanned tab. A refresh replaces it in place.
  const adopt = () => {
    const holder = document.getElementById('pi-side-unplanned-list');
    const node = document.querySelector('#pi-board .pi-backlog');
    if (holder && node) { holder.replaceChildren(node); }
  };

  const refreshBacklog = () => {
    const holder = document.getElementById('pi-side-unplanned-list');
    const tab = document.getElementById('pi-side-tab-unplanned');
    if (!holder || !tab) { return; }
    tab.hidden = !holder.querySelector('.pi-backlog');
    const cards = holder.querySelectorAll('.pi-card').length;
    document.getElementById('pi-side-unplanned-count').textContent = String(cards);
    // A feature without unplanned tasks is left out, unless the user asks for all of them; then it shows its
    // head only, to be ranked, broken down or removed (PB-220).
    const all = document.getElementById('pi-side-all-features')?.checked;
    holder.querySelectorAll('.pi-backlog__feature').forEach((group) => {
      const empty = Boolean(group.querySelector('.pi-backlog__empty'));
      group.classList.toggle('pi-backlog__feature--folded', empty);
      group.hidden = empty && !all;
    });
  };

  // The number of findings sits in the tab, the filter applies to the features after every refresh.
  const refresh = () => {
    adopt();
    refreshBacklog();
    const features = document.getElementById('pi-side-features-count');
    if (features) { features.textContent = String(document.querySelectorAll('#pi-board-features .pi-feature').length); }
    const found = document.querySelector('#pi-board-plan-check .pi-plan-check__count--findings');
    const badge = document.getElementById('pi-side-count');
    if (badge) { badge.textContent = found ? ((found.textContent.match(/\d[\d.,'’]*/) || [''])[0]) : ''; }
    const input = document.getElementById('pi-side-feature-filter');
    const words = input ? input.value.trim().toLowerCase().split(/\s+/).filter(Boolean) : [];
    document.querySelectorAll('#pi-board-features .pi-feature').forEach((item) => {
      const text = item.textContent.toLowerCase();
      item.hidden = !words.every((word) => text.includes(word));
    });
    apply();
  };

  const showTab = (name) => {
    setOpen(true);
    select(name);
  };

  // The task tab (PB-303): shown while a card is selected, closed with it.
  const showTask = () => {
    const tab = document.getElementById('pi-side-tab-task');
    if (!tab) { return; }
    tab.hidden = false;
    setOpen(true);
    select('task');
  };

  const hideTask = () => {
    const tab = document.getElementById('pi-side-tab-task');
    if (!tab) { return; }
    tab.hidden = true;
    if (wanted === 'task') { wanted = read(TAB_KEY); }
    apply();
    // The selection ends with the tab: the card loses its frame and its lines (PB-220, PB-610).
    document.dispatchEvent(new CustomEvent('pi-board:deselect'));
  };

  window.PiBoard = Object.assign(window.PiBoard || {}, { side: { showTask, hideTask, showTab } });

  document.addEventListener('DOMContentLoaded', () => {
    wanted = read(TAB_KEY);
    const stored = read(OPEN_KEY);
    setOpen(stored === null ? window.innerWidth >= WIDE : stored !== '0', false);
    apply();
  });

  // The panels are replaced by their own scripts first; this runs after the whole event.
  document.addEventListener('pi-board:rendered', () => { Promise.resolve().then(refresh); });

  document.addEventListener('input', (e) => {
    if (e.target.closest?.('#pi-side-feature-filter')) { refresh(); }
  });
  document.addEventListener('change', (e) => {
    if (e.target.id === 'pi-side-all-features') { refreshBacklog(); }
  });

  document.addEventListener('click', (e) => {
    const tab = e.target.closest?.('#pi-board-side [role="tab"]');
    if (tab) { select(tab.dataset.tab); return; }
    if (e.target.closest?.('.pi-side__close')) { setOpen(false); return; }
    // The toolbar button opens and closes the panel.
    if (e.target.closest?.('.pi-side-open')) { setOpen(!isOpen()); return; }
    // The findings button of the toolbar (PB-218) opens the plan check tab.
    if (e.target.closest?.('#pi-board-findings')) { setOpen(true); select('plan_check'); }
  });

  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape' && !e.target.closest?.('input, select, textarea') &&
        !document.getElementById('pi-side-tab-task')?.hidden) {
      hideTask();
      return;
    }
    const tab = e.target.closest?.('#pi-board-side [role="tab"]');
    if (!tab || (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft')) { return; }
    const all = shownTabs();
    const next = all[(all.indexOf(tab) + (e.key === 'ArrowRight' ? 1 : all.length - 1)) % all.length];
    select(next.dataset.tab);
    next.focus();
  });
})();
