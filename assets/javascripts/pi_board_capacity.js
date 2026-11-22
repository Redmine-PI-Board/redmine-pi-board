// PB-506: fills the empty fields of the capacity table. Neither action saves
// anything; the user checks the values and presses "Save".
(() => {
  'use strict';

  const blank = (input) => input.value.trim() === '';

  // "Fill row": the first value of the person's row goes into its empty fields.
  const fillRow = (row) => {
    const inputs = [...row.querySelectorAll('input[type="number"]')];
    const first = inputs.find((input) => !blank(input));
    if (!first) { return; }
    inputs.filter(blank).forEach((input) => { input.value = first.value; });
  };

  // "Copy from <previous PI>": each empty field gets the capacity of the same
  // person in the iteration with the same number, which the server put in data-previous.
  const copyPrevious = (form) => {
    form.querySelectorAll('input[data-previous]').forEach((input) => {
      if (blank(input)) { input.value = input.dataset.previous; }
    });
  };

  document.addEventListener('click', (e) => {
    const fill = e.target.closest?.('.pi-capacity__fill-row');
    if (fill) { fillRow(fill.closest('tr')); return; }
    const copy = e.target.closest?.('.pi-capacity__copy-previous');
    if (copy) { copyPrevious(copy.form); }
  });
})();
