require_relative '../support/pi_board_backlog_board'

# PB-307: the tasks of a breakdown can be given a person and an iteration from the dialog.
class ProgramBoardsBreakdownAssignTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, feature)
    { project_id: board.project.id, issue_id: feature.id, pi: PiBoardBacklogBoard::PI }
  end

  def test_an_open_task_has_a_list_for_its_person_and_one_for_its_iteration
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      get :breakdown, params: params(board, feature)

      assert_select "select.pi-breakdown__assign[data-kind=assignee][data-issue-id='#{task.id}']", 1
      assert_select "select.pi-breakdown__assign[data-kind=iteration][data-issue-id='#{task.id}']", 1
    end
  end

  def test_the_lists_carry_what_the_move_of_a_card_needs
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature)

      get :breakdown, params: params(board, feature)

      assert_select ".pi-breakdown__assign[data-move-url*='/issues/#{task.id}'][data-lock-version='#{task.lock_version}']" \
                    "[data-pi='#{PiBoardBacklogBoard::PI}']", 2
    end
  end

  def test_a_closed_task_has_no_lists
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, closed: true)

      get :breakdown, params: params(board, feature)

      assert_select '.pi-breakdown__assign', 0
    end
  end

  def test_read_only_users_have_no_lists
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      get :breakdown, params: params(board, feature)

      assert_select '.pi-breakdown__assign', 0
    end
  end

  def test_the_iteration_list_has_the_iterations_of_the_pi_without_locked_ones
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)

      get :breakdown, params: params(board, feature)

      names = css_select('select[data-kind=iteration] option').map(&:text) - ['–']
      assert_equal board.pi.iterations.reject(&:locked?).map(&:name), names
    end
  end

  def test_the_list_selects_the_current_person_and_iteration
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, iteration: 1)

      get :breakdown, params: params(board, feature)

      assert_select "select[data-kind=iteration][data-issue-id='#{task.id}'] option[selected]", 1
    end
  end
end
