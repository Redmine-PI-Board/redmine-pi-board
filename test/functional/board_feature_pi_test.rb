# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class BoardFeaturePiTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI
  OTHER = PiBoardBacklogBoard::OTHER_PI

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PI }.merge(extra)
  end

  def pi_of(board, feature) = board.context.pi_of(Issue.find(feature.id))
  def read_only(board) = board.user_with(:view_issues, :view_program_board).id

  # The messages of a refused action: each fits its action, not the message of a failed move.
  def errors = JSON.parse(response.body)['errors']

  def test_editors_get_the_actions_and_the_dialogs
    with_backlog_board do |board|
      board.task(parent: board.feature)

      get :show, params: params(board)

      assert board_data['backlog']['add_features']
      assert board_data['backlog']['groups'].first['feature']['remove']
      assert_select 'dialog#pi-board-add-feature', 1
      assert_select 'dialog#pi-board-new-feature', 1
    end
  end

  def test_read_only_users_get_no_actions
    with_backlog_board do |board|
      board.task(parent: board.feature)
      @request.session[:user_id] = read_only(board)

      get :show, params: params(board)

      assert_not board_data['backlog']['add_features']
      assert_nil board_data['backlog']['groups'].first['feature']['remove']
      assert_select 'dialog#pi-board-add-feature', 0
    end
  end

  def test_the_search_lists_the_candidates
    with_backlog_board do |board|
      candidate = board.feature(subject: 'Sunday Zopf', pi: OTHER)
      board.feature(subject: 'Sunday Brezel')

      request_to PiBoardFeaturesController, :get, :index, params: params(board, q: 'sunday')

      assert_response :success
      assert_equal [candidate.id], JSON.parse(response.body).pluck('id')
    end
  end

  def test_adding_a_feature_puts_it_into_the_pi
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)

      request_to PiBoardFeaturePisController, :post, :create, params: params(board, feature_id: feature.id, lock_version: feature.lock_version)

      assert_response :success
      assert_equal PI, pi_of(board, feature)
    end
  end

  def test_adding_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)
      @request.session[:user_id] = read_only(board)

      request_to PiBoardFeaturePisController, :post, :create, params: params(board, feature_id: feature.id)

      assert_response :forbidden
      assert_equal OTHER, pi_of(board, feature)
    end
  end

  def test_removing_a_feature_clears_its_pi_and_deletes_nothing
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      assert_no_difference 'Issue.count' do
        request_to PiBoardFeaturePisController, :delete, :destroy, params: params(board, feature_id: feature.id)
      end

      assert_response :success
      assert pi_of(board, feature).blank?
      assert_equal feature.id, task.reload.parent_id
    end
  end

  def test_a_feature_of_another_pi_cannot_be_removed_from_this_one
    with_backlog_board do |board|
      feature = board.feature(pi: OTHER)

      request_to PiBoardFeaturePisController, :delete, :destroy, params: params(board, feature_id: feature.id)

      assert_response :not_found
      assert_equal OTHER, pi_of(board, feature)
    end
  end

  def test_the_confirmation_lists_the_tasks_planned_in_the_pi
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, subject: 'Planned one', iteration: 1)
      board.task(parent: feature, subject: 'Still open')

      get :show, params: params(board)

      group = board_data['backlog']['groups'].find { |g| g['feature'] && g['feature']['id'] == feature.id }
      confirm = group['feature']['remove']['confirm']
      assert_includes confirm, 'Planned one'
      assert_not_includes confirm, 'Still open'
    end
  end

  def test_a_new_feature_is_created_in_the_pi
    with_backlog_board do |board|
      assert_difference 'Issue.count', 1 do
        request_to PiBoardFeaturesController, :post, :create, params: params(board, target_project_id: board.project.id, subject: 'Pre-order', days: '3')
      end

      assert_response :success
      issue = Issue.find(JSON.parse(response.body)['id'])
      assert_equal PI, board.context.pi_of(issue)
      assert_in_delta 24.0, issue.estimated_hours
    end
  end

  def test_a_new_feature_without_a_name_is_refused_with_a_message
    with_backlog_board do |board|
      assert_no_difference 'Issue.count' do
        request_to PiBoardFeaturesController, :post, :create, params: params(board, target_project_id: board.project.id, subject: '')
      end

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_feature_subject_missing)], JSON.parse(response.body)['errors']
    end
  end

  def test_a_pi_feature_that_is_gone_is_no_longer_on_the_board
    with_backlog_board do |board|
      request_to PiBoardFeaturePisController, :post, :create, params: { project_id: board.project.id, pi: PI, feature_id: 0 }

      assert_response :not_found
      assert_equal [I18n.t(:text_pi_board_not_found)], errors
    end
  end

  def test_a_new_pi_feature_needs_a_project_of_the_board
    with_backlog_board do |board|
      request_to PiBoardFeaturesController, :post, :create, params: { project_id: board.project.id, pi: PI, target_project_id: 0, subject: 'New' }

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_feature_project_invalid)], errors
    end
  end
end
