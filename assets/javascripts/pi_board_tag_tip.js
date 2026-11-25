// The extra tags of a card (PB-224) in a tooltip: shown on hover and on keyboard focus of the tags, hidden on leaving,
// on Escape and on scrolling. It sits in the body, because a cell clips what is inside it.
(() => {
  'use strict';

  let tip = null;
  let owner = null;

  const element = () => {
    if (!tip) {
      tip = document.createElement('div');
      tip.id = 'pi-board-tag-tip';
      tip.className = 'pi-tag-tip';
      tip.setAttribute('role', 'tooltip');
      tip.hidden = true;
      document.body.appendChild(tip);
    }
    return tip;
  };

  const hide = () => {
    if (tip) { tip.hidden = true; }
    owner?.removeAttribute('aria-describedby');
    owner = null;
  };

  const show = (tags) => {
    if (owner === tags) { return; }
    hide();
    owner = tags;
    const box = element();
    box.textContent = tags.dataset.more;
    box.hidden = false;
    const spot = tags.getBoundingClientRect();
    const below = spot.bottom + 2 + box.offsetHeight <= window.innerHeight;
    box.style.top = `${below ? spot.bottom + 2 : Math.max(0, spot.top - 2 - box.offsetHeight)}px`;
    box.style.left = `${Math.max(4, Math.min(spot.left, window.innerWidth - box.offsetWidth - 4))}px`;
    tags.setAttribute('aria-describedby', box.id);
  };

  const tagsOf = (target) => target.closest?.('.pi-card__tags[data-more]');

  document.addEventListener('mouseover', (e) => {
    const tags = tagsOf(e.target);
    if (tags) { show(tags); }
  });
  document.addEventListener('mouseout', (e) => {
    if (owner && !owner.contains(e.relatedTarget) && document.activeElement !== owner) { hide(); }
  });
  document.addEventListener('focusin', (e) => {
    const tags = tagsOf(e.target);
    if (tags) { show(tags); }
  });
  document.addEventListener('focusout', (e) => {
    if (owner && e.target === owner) { hide(); }
  });
  document.addEventListener('keydown', (e) => {
    if (e.key === 'Escape') { hide(); }
  });
  // Scroll events do not bubble; the capture phase also catches the cells' own scrolling.
  document.addEventListener('scroll', hide, true);
})();
