// The estimates in Redmine's issue form, in days (_form.html.erb of pi_board_issue_estimates). Each field for days takes
// the place of Redmine's own field, which is hidden, keeps the hours and is what is sent. Redmine brings a new form when
// the tracker, the status or the project changes, and this script with it.
(() => {
  'use strict';

  // Hours rounded as the board saves them (to_hours of PiBoardContext).
  const toHours = (days, hoursPerDay) => Math.round(Number(days.replace(',', '.')) * hoursPerDay * 1e6) / 1e6;

  document.querySelectorAll('.pi-board-estimate').forEach((estimate) => {
    const days = estimate.querySelector('input');
    const hours = document.getElementById(days.dataset.field);
    if (!hours) { return; }

    // The days are rounded for the eye. An estimate that nobody changed keeps the hours it has.
    const keepHours = () => {
      if (days.value === days.defaultValue) {
        hours.value = days.dataset.hours;
      } else if (days.validity.valid) { // the browser does not send a form with a text that is no number
        hours.value = days.value.trim() && toHours(days.value, days.dataset.hoursPerDay);
      }
    };

    [...hours.labels].forEach((label) => { label.htmlFor = days.id; });
    if (hours.nextSibling?.nodeType === Node.TEXT_NODE) { hours.nextSibling.remove(); } // Redmine's "Hours"
    hours.type = 'hidden';
    hours.before(...estimate.childNodes); // next to the label, where Redmine marks a field with an error
    estimate.remove();
    days.addEventListener('input', keepHours);
    window.addEventListener('pageshow', keepHours); // after "Back", when the browser puts the days in again that were typed
    keepHours();
  });
})();
