require_relative '../support/pi_board_backlog_board'

class ProgramBoardsBreakdownTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, feature, extra = {})
    { project_id: board.project.id, issue_id: feature.id }.merge(extra)
  end

  def test_the_backlog_and_the_panel_open_the_breakdown
    with_backlog_board do |board|
      feature = board.feature

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select ".pi-backlog__breakdown[data-breakdown-url*='/features/#{feature.id}/breakdown']", 1
      assert_select ".pi-feature__breakdown[data-breakdown-url*='/features/#{feature.id}/breakdown']", 1
      assert_select 'dialog#pi-board-breakdown', 1
    end
  end

  def test_shows_the_feature_its_tasks_and_the_sum_in_days
    with_backlog_board do |board|
      feature = board.feature(subject: 'Login', estimate: 40)
      board.task(parent: feature, subject: 'Apple', estimate: 16)
      board.task(parent: feature, subject: 'Google', estimate: 8)

      get :breakdown, params: params(board, feature)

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

      get :breakdown, params: params(board, feature)

      assert_select '.pi-breakdown__sum', text: /1 d/
      assert_select '.pi-breakdown__estimate', 0
    end
  end

  def test_read_only_users_see_the_breakdown_without_the_input_line
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      get :breakdown, params: params(board, feature)

      assert_response :success
      assert_select '.pi-breakdown__row', 1
      assert_select '.pi-breakdown__form', 0
    end
  end

  def test_editors_get_the_input_line
    with_backlog_board do |board|
      get :breakdown, params: params(board, board.feature)

      assert_select 'form.pi-breakdown__form input.pi-breakdown__line', 1
    end
  end

  def test_creating_a_task_makes_a_redmine_issue_under_the_feature
    with_backlog_board do |board|
      feature = board.feature

      assert_difference 'Issue.count', 1 do
        post :create_task, params: params(board, feature, line: 'Login with Apple 2')
      end

      assert_response :success
      task = Issue.find(JSON.parse(response.body)['id'])
      assert_equal 'Login with Apple', task.subject
      assert_in_delta 16.0, task.estimated_hours
      assert_equal feature.id, task.parent_id
    end
  end

  def test_a_line_without_an_estimate_is_refused_with_a_message
    with_backlog_board do |board|
      feature = board.feature

      assert_no_difference 'Issue.count' do
        post :create_task, params: params(board, feature, line: 'Login with Apple')
      end

      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_task_line_invalid)], JSON.parse(response.body)['errors']
    end
  end

  def test_creating_a_task_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      assert_no_difference 'Issue.count' do
        post :create_task, params: params(board, feature, line: 'Login 2')
      end

      assert_response :forbidden
    end
  end

  def test_an_unknown_feature_is_not_found
    with_backlog_board do |board|
      get :breakdown, params: { project_id: board.project.id, issue_id: 0 }

      assert_response :not_found
    end
  end
end
