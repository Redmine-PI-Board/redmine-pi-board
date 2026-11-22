# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsCellTaskTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI
  OTHER = PiBoardBacklogBoard::OTHER_PI

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {}) = { project_id: board.project.id, pi: PI }.merge(extra)
  def read_only(board) = board.user_with(:view_issues, :view_program_board).id

  def cell_params(board, feature, person, extra = {})
    params(board, { feature_id: feature.id, subject: 'Login', days: '2', assignee_id: person.id,
                    team_id: board.context.teams.first.id, iteration_id: board.version(1).id }.merge(extra))
  end

  # Whether the cells of an iteration offer "Add task".
  def add_task?(iteration)
    cells_data.select { |cell| cell['iteration_id'] == iteration.id.to_s }.all? { |cell| cell['add_task'] }
  end

  def test_the_open_cells_offer_the_action_and_the_form_to_editors
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: params(board)

      assert add_task?(board.version(1))
      assert_select 'dialog#pi-board-cell-task form.pi-cell-task__form', 1
    end
  end

  def test_a_locked_iteration_has_no_action
    with_backlog_board do |board|
      board.version(2).update!(status: 'locked')

      get :show, params: params(board)

      assert_not add_task?(board.version(2))
      assert add_task?(board.version(1))
    end
  end

  def test_read_only_users_get_neither_the_action_nor_the_form
    with_backlog_board do |board|
      @request.session[:user_id] = read_only(board)

      get :show, params: params(board)

      assert_select '.pi-cell__add-task', 0
      assert_select 'dialog#pi-board-cell-task', 0
    end
  end

  def test_the_form_offers_the_features_of_this_pi_only
    with_backlog_board do |board|
      mine = board.feature(subject: 'Mine')
      elsewhere = board.feature(subject: 'Elsewhere', pi: OTHER)
      board.task(parent: elsewhere, iteration: 1)

      get :show, params: params(board)

      assert_select "#pi-cell-task-feature option[value='#{mine.id}']", 1
      assert_select "#pi-cell-task-feature option[value='#{elsewhere.id}']", 0
    end
  end

  def test_creating_a_task_in_a_cell
    with_backlog_board do |board|
      feature = board.feature
      person = board.member

      assert_difference 'Issue.count', 1 do
        request_to PiBoardTasksController, :post, :create, params: cell_params(board, feature, person)
      end

      assert_response :success
      task = Issue.find(JSON.parse(response.body)['id'])
      assert_equal feature.id, task.parent_id
      assert_equal person.id, task.assigned_to_id
      assert_equal board.version(1).id, task.fixed_version_id
      assert_in_delta 16.0, task.estimated_hours
    end
  end

  def test_missing_fields_are_named_by_field
    with_backlog_board do |board|
      feature = board.feature
      person = board.member

      assert_no_difference 'Issue.count' do
        request_to PiBoardTasksController, :post, :create, params: cell_params(board, feature, person, subject: '', days: 'x')
      end

      assert_response :unprocessable_content
      assert_equal %w[subject days], JSON.parse(response.body)['fields'].keys
    end
  end

  def test_a_feature_of_another_pi_is_refused
    with_backlog_board do |board|
      elsewhere = board.feature(pi: OTHER)
      person = board.member

      assert_no_difference 'Issue.count' do
        request_to PiBoardTasksController, :post, :create, params: cell_params(board, elsewhere, person)
      end

      assert_response :unprocessable_content
      assert_equal ['feature'], JSON.parse(response.body)['fields'].keys
    end
  end

  def test_creating_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature
      person = board.member
      @request.session[:user_id] = read_only(board)

      assert_no_difference 'Issue.count' do
        request_to PiBoardTasksController, :post, :create, params: cell_params(board, feature, person)
      end

      assert_response :forbidden
    end
  end
end
