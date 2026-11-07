(function ($) {
  'use strict';

  function lastTerm(value) { return value.split(/,\s*/).pop(); }

  // Redmine sets up the relation field's autocompletion itself. The first time
  // the field gets the focus, the suggestions are switched to the plugin's search
  // (number contains the typed digits) and start at one character. The form is
  // loaded when someone clicks "Add", so this cannot run at page load.
  $(document).on('focusin', '#relation_issue_to_id', function () {
    var field = $(this);
    var config = document.getElementById('pi-board-issue-search');
    if (!config || field.data('piBoardSearch') || !field.autocomplete('instance')) { return; }

    field.data('piBoardSearch', true);
    field.autocomplete('option', {
      minLength: 1,
      source: function (request, response) {
        $.getJSON(config.dataset.url, { term: lastTerm(request.term) }, response);
      }
    });
  });
})(jQuery);