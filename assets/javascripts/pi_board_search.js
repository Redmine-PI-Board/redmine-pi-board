// The live search: the cards that match are marked while typing, with a count; Enter and Shift+Enter
// step through them, Escape clears. All cards count, also those in collapsed rows or behind "+ n more": a jump
// opens them. The rule is the server's (PiBoardCardFilter#match?): digits are the whole issue number, anything else part of the subject.
(() => {
  'use strict';

  const DELAY = 150;

  let matches = [];
  let current = -1;
  let visited = false; // whether the current match was jumped to already
  let marked = false; // whether any card carries a mark
  let pending = false; // whether typing waits for its mark
  let timer = null;
  let initial = true;

  const input = () => document.getElementById('pi-card-filter-search');
  const counter = () => document.getElementById('pi-card-filter-count');
  const allCards = () => [...document.querySelectorAll('#pi-board .pi-card, #pi-side-unplanned .pi-card')];
  const term = () => (input() ? input().value.trim().replace(/^#/, '').toLowerCase() : '');

  const matching = (card, text) => {
    if (/^\d+$/.test(text)) { return card.dataset.issueId === text; }
    const subject = card.querySelector('.pi-card__subject');
    return Boolean(subject) && subject.textContent.toLowerCase().includes(text);
  };

  const showCurrent = () => {
    document.querySelectorAll('.pi-card--current-match').forEach((card) => card.classList.remove('pi-card--current-match'));
    if (current >= 0 && matches[current]) { matches[current].classList.add('pi-card--current-match'); }
    const label = counter();
    if (!label) { return; }
    if (term() === '') { label.textContent = ''; } else if (matches.length === 0) { label.textContent = label.dataset.none || ''; } else {
      label.textContent = (label.dataset.count || '').replace('%{current}', String(current + 1))
        .replace('%{count}', String(matches.length));
    }
  };

  // Marks the matching cards with data-match, as the server does for a search in the address.
  const mark = (keepId, layout) => {
    const text = term();
    const searching = text !== '';
    if (!searching && !marked) { return; }
    document.getElementById('pi-board')?.classList.toggle('pi-board--searching', searching);
    matches = [];
    allCards().forEach((card) => {
      if (searching && matching(card, text)) {
        card.dataset.match = 'true';
        matches.push(card);
      } else {
        delete card.dataset.match;
      }
    });
    marked = searching;
    const index = keepId ? matches.findIndex((card) => card.dataset.issueId === keepId) : -1;
    if (index === -1) { visited = false; }
    current = matches.length === 0 ? -1 : Math.max(index, 0);
    showCurrent();
    if (layout) { window.PiBoard.layout?.refresh(); }
  };

  const withSearch = (url, value) => {
    if (value) { url.searchParams.set('q', value); } else { url.searchParams.delete('q'); }
    return url;
  };

  // The search goes into the address and into the board's refresh: the server marks the cards that
  // come with a refresh by the search the user sees, not by the one the page was opened with.
  const keepInAddress = () => {
    const value = input().value.trim();
    window.history.replaceState(window.history.state, '', withSearch(new URL(window.location.href), value));
    const root = document.getElementById('pi-board');
    if (root?.dataset.gridUrl) {
      const grid = withSearch(new URL(root.dataset.gridUrl, window.location.href), value);
      root.dataset.gridUrl = grid.pathname + grid.search;
    }
  };

  const settle = () => {
    clearTimeout(timer);
    pending = false;
    visited = false;
    mark(null, true);
    keepInAddress();
  };

  const jump = (step) => {
    if (matches.length === 0) { return; }
    if (visited) { current = (current + step + matches.length) % matches.length; }
    visited = true;
    const card = matches[current];
    window.PiBoard.layout?.reveal(card);
    if (card.closest('#pi-side-unplanned')) { window.PiBoard.side?.showTab('unplanned'); }
    showCurrent();
    card.scrollIntoView({ block: 'center', inline: 'center' });
  };

  document.addEventListener('input', (e) => {
    if (!e.target.closest?.('#pi-card-filter-search')) { return; }
    pending = true;
    clearTimeout(timer);
    timer = setTimeout(settle, DELAY);
  });

  // ‹ and › step like Shift+Enter and Enter.
  document.addEventListener('click', (e) => {
    const step = e.target.closest?.('.pi-search__step');
    if (!step) { return; }
    if (pending) { settle(); }
    jump(Number(step.dataset.step));
  });

  document.addEventListener('keydown', (e) => {
    if (!e.target.closest?.('#pi-card-filter-search')) { return; }
    if (e.key === 'Enter') {
      e.preventDefault();
      if (pending) { settle(); }
      jump(e.shiftKey ? -1 : 1);
    } else if (e.key === 'Escape') {
      e.preventDefault();
      input().value = '';
      settle();
    }
  });

  // A refresh brings the cards anew: mark them again and keep the current match. A board loaded with a search
  // goes to its first match once, after the layout has had its turn.
  document.addEventListener('pi-board:rendered', () => {
    const keep = current >= 0 && matches[current] ? matches[current].dataset.issueId : null;
    mark(keep, false);
    if (initial) {
      initial = false;
      if (matches.length > 0) { setTimeout(() => jump(0), 150); }
    }
  });
})();
