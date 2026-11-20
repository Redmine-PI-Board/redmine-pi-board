require_relative '../support/pi_board_backlog_board'

class ProgramBoardsLayoutTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def test_the_board_offers_the_switch_for_compact_cards_and_the_hint_for_the_rows
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select 'input#pi-board-compact-toggle[data-lane-title]', 1
      assert_select 'label', text: /#{Regexp.escape(I18n.t(:label_pi_board_compact))}/
    end
  end

  def test_the_choice_is_made_in_the_browser_so_the_server_sends_no_compact_board
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '#pi-board.pi-board--compact', 0
    end
  end

  def test_the_rows_have_headers_that_can_be_collapsed
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '#pi-board .pi-board__team + .pi-cell[data-team-id]', minimum: 1
    end
  end
end
