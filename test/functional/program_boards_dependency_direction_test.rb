# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class ProgramBoardsDependencyDirectionTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def test_the_legend_next_to_the_switch_explains_the_direction
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-lines-legend__item', text: /waits for/
    end
  end
end
