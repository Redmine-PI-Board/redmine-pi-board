# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# PB-609: a dependency line starts at the dependent task and its arrowhead points at the predecessor. The
# script cannot run here (the repository has no browser tests), so this pins the direction it draws.
class PiBoardDependencyDirectionTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def script = File.read(File.expand_path('../../assets/javascripts/pi_board_lines.js', __dir__))

  def test_the_line_is_drawn_from_the_dependent_task_to_the_predecessor
    assert_includes script, "setAttribute('d', pathData(to, from, origin))"
    assert_not_includes script, "setAttribute('d', pathData(from, to, origin))"
  end

  def test_the_arrowhead_stays_at_the_end_of_the_line
    assert_includes script, "setAttribute('marker-end'"
    assert_not_includes script, "setAttribute('marker-start'"
  end

  def test_the_legend_explains_the_direction
    text = I18n.t(:label_pi_board_dependency_line)

    assert_match(/waits for/, text)
    assert_no_match(/arrow at the dependent task/, text)
  end
end
