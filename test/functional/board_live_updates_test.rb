# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The board listens for live updates only while they are switched on.
class BoardLiveUpdatesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def show(board, live:)
    with_settings(plugin_redmine_pi_board: board.settings.merge('live_updates' => live ? '1' : '0', 'refresh_interval' => '15')) do
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
    end
    assert_response :success
  end

  def test_with_live_updates_the_board_knows_where_to_listen
    with_backlog_board do |board|
      show(board, live: true)

      assert_select "#pi-board-live[data-cable-url='/pi_board/cable'][data-project-id='#{board.project.id}']" \
                    "[data-client-url*='actioncable.esm']", 1
      assert_select "script[src*='pi_board_live']", 1
      assert_select "#pi-board[data-refresh-interval='15']", 1 # polling goes on as the fallback
    end
  end

  def test_without_live_updates_the_board_only_polls
    with_backlog_board do |board|
      show(board, live: false)

      assert_select '#pi-board-live', 0
      assert_select "script[src*='pi_board_live']", 0
    end
  end
end
