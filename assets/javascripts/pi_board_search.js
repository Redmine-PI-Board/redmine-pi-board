(function () {
  'use strict';
  // PB-205: when the board is loaded with a search, the first matching card is scrolled into view,
  // also inside a cell that scrolls. A refresh does not scroll again.
  document.addEventListener('pi-board:rendered', function () {
    var first = document.querySelector('#pi-board .pi-card[data-match]');
    if (first) { first.scrollIntoView({ block: 'center', inline: 'center' }); }
  }, { once: true });
})();
