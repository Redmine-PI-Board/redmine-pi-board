# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# IAEDP-161: every action of the board answers with a message that fits it, not
# with the message of a failed move.
class ProgramBoardsErrorMessagesTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI

  def setup
    @request.session[:user_id] = 1
  end

  def errors = JSON.parse(response.body)['errors']

  def test_a_pi_feature_that_is_gone_is_no_longer_on_the_board
    with_backlog_board do |board|
      post :add_feature, params: { project_id: board.project.id, pi: PI, issue_id: 0 }

      assert_response :not_found
      assert_equal [I18n.t(:text_pi_board_not_found)], errors
    end
  end

  def test_a_task_for_a_cell_that_is_gone_names_the_cell
    with_backlog_board do |board|
      feature = board.feature
      post :create_cell_task, params: { project_id: board.project.id, pi: PI, feature_id: feature.id, subject: 'New',
                                        days: '1', assignee_id: 1, team_id: 'No such team' }

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_cell_invalid)], errors
    end
  end

  def test_a_new_pi_feature_needs_a_project_of_the_board
    with_backlog_board do |board|
      post :create_feature, params: { project_id: board.project.id, pi: PI, target_project_id: 0, subject: 'New' }

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_feature_project_invalid)], errors
    end
  end
end
