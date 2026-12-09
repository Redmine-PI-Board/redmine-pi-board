// The tooltips of the cards in one style: the card's own (number, subject, status, person, estimate), its
// icons (warnings, dependencies in one iteration, overlap, no PI-Feature, done), its forecast and its extra
// tags. An element with data-tip has one; the innermost one under the pointer or with the keyboard focus
// wins, so an icon's text is never hidden behind the card's. Shown after a short pause on hover and at
// once on keyboard focus; hidden on leaving, on Escape, on scrolling and when a drag starts. The browser's
// own title tooltips looked different in every browser and stacked on top of each other inside a card.
// The tooltip sits in the body, because a cell clips what is inside it.
(() => {
  'use strict';

  const DELAY = 300; // ms: no tooltip flashes up while the pointer only crosses the board

  let tip = null;
  let owner = null; // the element whose tooltip is shown
  let pending = null; // the element whose tooltip shows when the pointer rests
  let timer = null;

  const element = () => {
    if (!tip) {
      tip = document.createElement('div');
      tip.id = 'pi-board-tip';
      tip.className = 'pi-tip';
      tip.setAttribute('role', 'tooltip');
      tip.hidden = true;
      document.body.appendChild(tip);
    }
    return tip;
  };

  const hide = () => {
    clearTimeout(timer);
    pending = null;
    if (tip) { tip.hidden = true; }
    owner?.removeAttribute('aria-describedby');
    owner = null;
  };

  // An element a refresh replaced during the pause has no place on the page any more.
  const show = (target) => {
    if (owner === target || !target.isConnected) { return; }
    hide();
    owner = target;
    const box = element();
    box.textContent = target.dataset.tip;
    box.hidden = false;
    const spot = target.getBoundingClientRect();
    const below = spot.bottom + 2 + box.offsetHeight <= window.innerHeight;
    box.style.top = `${below ? spot.bottom + 2 : Math.max(0, spot.top - 2 - box.offsetHeight)}px`;
    box.style.left = `${Math.max(4, Math.min(spot.left, window.innerWidth - box.offsetWidth - 4))}px`;
    target.setAttribute('aria-describedby', box.id);
  };

  const later = (target) => {
    if (pending === target) { return; }
    clearTimeout(timer);
    pending = target;
    timer = setTimeout(() => show(target), DELAY);
  };

  const tipOf = (node) => node.closest?.('#pi-board [data-tip], #pi-board-side [data-tip]');

  // On every move, not only on entering an element: after a scroll, which hides the tooltip, it comes back
  // as soon as the pointer moves again on the same card.
  document.addEventListener('mousemove', (e) => {
    const target = tipOf(e.target);
    if (target === owner && owner) { return; }
    if (owner && document.activeElement === owner) { return; }
    if (owner || (pending && pending !== target)) { hide(); }
    if (target) { later(target); }
  });
  document.addEventListener('mouseout', (e) => {
    if (!e.relatedTarget && document.activeElement !== owner) { hide(); } // the pointer left the window
  });
  document.addEventListener('focusin', (e) => {
    const target = tipOf(e.target);
    if (target) { show(target); }
  });
  document.addEventListener('focusout', (e) => {
    if (owner && e.target === owner) { hide(); }
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { hide(); }
  });
  document.addEventListener('dragstart', hide);
  // A shown tooltip would stay where its element was; one still waiting is placed when it shows, so the
  // wait goes on (a browser scrolls an element into view before it reports the pointer on it). Scroll
  // events do not bubble; the capture phase also catches the cells' own scrolling.
  document.addEventListener('scroll', () => { if (owner) { hide(); } }, true);
})();
