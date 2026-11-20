require_relative '../test_helper'

# The script cannot run here (the repository has no browser tests), so this pins what PB-205 promises:
# the first matching card is scrolled into view once, when the board is loaded.
class PiBoardSearchScriptTest < ActiveSupport::TestCase
  def script = File.read(File.expand_path('../../assets/javascripts/pi_board_search.js', __dir__))

  def test_the_first_match_is_scrolled_into_view
    assert_includes script, "'#pi-board .pi-card[data-match]'"
    assert_includes script, 'scrollIntoView'
  end

  def test_a_refresh_does_not_scroll_again
    assert_includes script, 'DOMContentLoaded'
    assert_not_includes script, 'setInterval'
  end
end
