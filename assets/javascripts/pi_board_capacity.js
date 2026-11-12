// PB-506: fills the empty fields of the capacity table. Neither action saves
// anything; the user checks the values and presses "Save".
(function () {
  'use strict';

  function blank(input) { return input.value.trim() === ''; }

  // "Fill row": the first value of the person's row goes into its empty fields.
  function fillRow(row) {
    var inputs = Array.prototype.slice.call(row.querySelectorAll('input[type="number"]'));
    var first = inputs.filter(function (input) { return !blank(input); })[0];
    if (!first) { return; }
    inputs.forEach(function (input) { if (blank(input)) { input.value = first.value; } });
  }

  // "Copy from <previous PI>": each empty field gets the capacity of the same
  // person in the iteration with the same number, which the server put in data-previous.
  function copyPrevious(form) {
    form.querySelectorAll('input[data-previous]').forEach(function (input) {
      if (blank(input)) { input.value = input.dataset.previous; }
    });
  }

  document.addEventListener('click', function (e) {
    if (!e.target.closest) { return; }
    var fill = e.target.closest('.pi-capacity__fill-row');
    if (fill) { fillRow(fill.closest('tr')); return; }
    var copy = e.target.closest('.pi-capacity__copy-previous');
    if (copy) { copyPrevious(copy.form); }
  });
})();
