# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-609: a dependency line starts at the dependent task and its arrowhead points at the predecessor
# (drawn in a browser test, test/system); the legend says so.
class PiBoardDependencyDirectionTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_the_legend_explains_the_direction
    text = I18n.t(:label_pi_board_dependency_line)

    assert_match(/waits for/, text)
    assert_no_match(/arrow at the dependent task/, text)
  end
end
