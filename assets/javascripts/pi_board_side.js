// The side panel (PB-220): one area beside the board with a tab for each panel (features, plan check).
// It can be closed; the board then gets the full width. The tab and the state are remembered.
(() => {
  'use strict';

  const TAB_KEY = 'piBoardSideTab';
  const OPEN_KEY = 'piBoardSideOpen';
  // Without a choice of the user, the panel starts open only where the board keeps room beside it (PB-220).
  const WIDE = 1700;

  // The storage may be blocked; the panel then simply starts open on its first tab.
  const read = (key) => {
    try { return window.localStorage.getItem(key); } catch (error) { return error && null; }
  };
  const write = (key, value) => {
    try { window.localStorage.setItem(key, value); } catch (error) { return error; }
    return value;
  };

  const root = () => document.getElementById('pi-board-side');
  const tabs = () => [...document.querySelectorAll('#pi-board-side [role="tab"]')];

  const select = (name) => {
    const names = tabs().map((tab) => tab.dataset.tab);
    if (names.length === 0) { return; }
    const current = names.indexOf(name) === -1 ? names[0] : name;
    tabs().forEach((tab) => {
      const on = tab.dataset.tab === current;
      tab.setAttribute('aria-selected', on ? 'true' : 'false');
      tab.tabIndex = on ? 0 : -1;
    });
    root().querySelectorAll('.pi-side__body').forEach((body) => { body.hidden = body.dataset.tab !== current; });
    write(TAB_KEY, current);
  };

  const setOpen = (open, remember = true) => {
    document.querySelector('.pi-board-layout')?.classList.toggle('pi-board-layout--side-closed', !open);
    if (remember) { write(OPEN_KEY, open ? '1' : '0'); }
    window.PiBoard.layout?.refresh();
  };

  // The number of findings sits in the tab, the filter applies to the features after every refresh.
  const refresh = () => {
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
  };

  document.addEventListener('DOMContentLoaded', () => {
    select(read(TAB_KEY));
    const stored = read(OPEN_KEY);
    setOpen(stored === null ? window.innerWidth >= WIDE : stored !== '0', false);
  });

  // The panels are replaced by their own scripts first; this runs after the whole event.
  document.addEventListener('pi-board:rendered', () => { Promise.resolve().then(refresh); });

  document.addEventListener('input', (e) => {
    if (e.target.closest?.('#pi-side-feature-filter')) { refresh(); }
  });

  document.addEventListener('click', (e) => {
    const tab = e.target.closest?.('#pi-board-side [role="tab"]');
    if (tab) { select(tab.dataset.tab); return; }
    if (e.target.closest?.('.pi-side__close')) { setOpen(false); return; }
    if (e.target.closest?.('.pi-side-open')) { setOpen(true); return; }
    // The findings button of the toolbar (PB-218) opens the plan check tab.
    if (e.target.closest?.('#pi-board-findings')) { setOpen(true); select('plan_check'); }
  });

  document.addEventListener('keydown', (e) => {
    const tab = e.target.closest?.('#pi-board-side [role="tab"]');
    if (!tab || (e.key !== 'ArrowRight' && e.key !== 'ArrowLeft')) { return; }
    const all = tabs();
    const next = all[(all.indexOf(tab) + (e.key === 'ArrowRight' ? 1 : all.length - 1)) % all.length];
    select(next.dataset.tab);
    next.focus();
  });
})();
