# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsBreakdownTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, feature, extra = {})
    { project_id: board.project.id, feature_id: feature.id }.merge(extra)
  end

  def test_the_backlog_and_the_panel_open_the_breakdown
    with_backlog_board do |board|
      feature = board.feature

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_includes board_data['backlog']['groups'].first['feature']['breakdown_url'], "/features/#{feature.id}/breakdown"
      assert_select panel('features'), ".pi-feature__breakdown[data-breakdown-url*='/features/#{feature.id}/breakdown']", 1
      assert_select 'dialog#pi-board-breakdown', 1
    end
  end

  def test_shows_the_feature_its_tasks_and_the_sum_in_days
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', estimate: 40)
      board.task(parent: feature, subject: 'Apple', estimate: 16)
      board.task(parent: feature, subject: 'Google', estimate: 8)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_response :success
      assert_select '.pi-breakdown__row', 2
      assert_select '.pi-breakdown__estimate', text: /5 d/
      assert_select '.pi-breakdown__sum', text: /3 d/
      assert_select '.pi-breakdown__gap--open', text: /2 d/
    end
  end

  def test_a_feature_without_an_estimate_shows_only_the_sum
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, estimate: 8)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select '.pi-breakdown__sum', text: /1 d/
      assert_select '.pi-breakdown__estimate', 0
    end
  end

  def test_the_issue_number_of_a_task_opens_the_issue_in_a_new_tab
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_select ".pi-breakdown__row a[href='/issues/#{task.id}'][target=_blank][rel~=noopener]", 1
    end
  end

  def test_read_only_users_see_the_breakdown_without_the_form
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      request_to PiBoardBreakdownsController, :get, :show, params: params(board, feature)

      assert_response :success
      assert_select '.pi-breakdown__row', 1
      assert_select '.pi-breakdown__form', 0
    end
  end

  def test_the_form_has_the_type_the_name_and_the_estimate_in_this_order
    with_backlog_board do |board|
      request_to PiBoardBreakdownsController, :get, :show, params: params(board, board.feature)

      fields = css_select('form.pi-breakdown__form select, form.pi-breakdown__form input, form.pi-breakdown__form button')

      assert_equal %w[tracker_id subject days], fields.first(3).pluck('name')
      assert_equal 'submit', fields.last['type']
      assert_equal 4, fields.size
      assert_select 'form.pi-breakdown__form [tabindex]', 0
    end
  end

  def test_the_add_button_stands_apart_from_the_data_fields
    with_backlog_board do |board|
      request_to PiBoardBreakdownsController, :get, :show, params: params(board, board.feature)

      assert_select 'form.pi-breakdown__form .pi-breakdown__actions button[type=submit]', 1
      assert_select 'form.pi-breakdown__form .pi-breakdown__fields .pi-breakdown__field button', 0
    end
  end

  def test_the_type_is_a_field_even_with_one_task_tracker
    with_backlog_board do |board|
      request_to PiBoardBreakdownsController, :get, :show, params: params(board, board.feature)

      assert_select 'select.pi-breakdown__tracker option', 1
    end
  end

  def test_the_estimate_is_its_own_field
    with_backlog_board do |board|
      request_to PiBoardBreakdownsController, :get, :show, params: params(board, board.feature)

      assert_select 'input.pi-breakdown__days[name=days]', 1
      assert_select 'input[name=line]', 0
    end
  end

  def test_creating_a_task_makes_a_redmine_issue_under_the_feature
    with_backlog_board do |board|
      feature = board.feature

      assert_difference 'Issue.count', 1 do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login with Apple', days: '2')
      end

      assert_response :success
      task = Issue.find(JSON.parse(response.body)['id'])
      assert_equal 'Login with Apple', task.subject
      assert_in_delta 16.0, task.estimated_hours
      assert_equal feature.id, task.parent_id
    end
  end

  def test_a_comma_in_the_estimate_is_accepted
    with_backlog_board do |board|
      request_to PiBoardFeatureTasksController, :post, :create, params: params(board, board.feature, subject: 'Fix', days: '1,5')

      assert_response :success
      assert_in_delta 12.0, Issue.find(JSON.parse(response.body)['id']).estimated_hours
    end
  end

  def test_a_missing_name_is_refused_with_a_message
    with_backlog_board do |board|
      feature = board.feature

      assert_no_difference 'Issue.count' do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: '', days: '2')
      end

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_task_subject_missing)], JSON.parse(response.body)['errors']
    end
  end

  def test_an_estimate_that_is_no_number_above_zero_is_refused_with_a_message
    with_backlog_board do |board|
      feature = board.feature

      %w[abc 0 -1].each do |days|
        assert_no_difference 'Issue.count' do
          request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login', days: days)
        end

        assert_response :unprocessable_content
        assert_equal [I18n.t(:text_pi_board_task_days_invalid)], JSON.parse(response.body)['errors']
      end
    end
  end

  def test_creating_a_task_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      assert_no_difference 'Issue.count' do
        request_to PiBoardFeatureTasksController, :post, :create, params: params(board, feature, subject: 'Login', days: '2')
      end

      assert_response :forbidden
    end
  end

  def test_an_unknown_feature_is_not_found
    with_backlog_board do |board|
      request_to PiBoardBreakdownsController, :get, :show, params: { project_id: board.project.id, feature_id: 0 }

      assert_response :not_found
    end
  end
end
