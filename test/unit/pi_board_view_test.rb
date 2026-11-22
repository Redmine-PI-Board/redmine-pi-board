# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_backlog_board'

# PB-908: a board view is built the same way from a request and from its own
# parameters (to build it again later), so both share their cache entries.
class PiBoardViewTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_a_view_is_built_again_from_its_parameters
    with_backlog_board do |board|
      request = ActionController::Parameters.new(pi: PiBoardBacklogBoard::PI, lanes: 'teams', teams: ['Alpha'],
                                                 hide_closed: '1', q: 'zopf', stamp: 'ignored', project_id: '1')
      view = PiBoardView.new(board.project, request)
      again = PiBoardView.new(board.project, view.to_params)

      assert_equal view.to_params, again.to_params
      assert_equal({ pi: PiBoardBacklogBoard::PI, lanes: 'teams', teams: ['Alpha'], hide_closed: '1', q: 'zopf' }, view.to_params)
      assert_equal view.grid.stamp, again.grid.stamp
    end
  end

  def test_without_a_pi_the_current_one_or_none
    with_backlog_board do |board|
      assert_nil PiBoardView.new(board.project, { pi: '1999-PI1' }, current_pi: false).pi
    end
  end
end
