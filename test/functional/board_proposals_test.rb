# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'

# The proposals of the plan check and applying the ticked moves.
class BoardProposalsTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport

  EDITOR = [:view_issues, :edit_issues, :view_program_board, :edit_program_board].freeze

  def setup
    @request.session[:user_id] = 1
    travel_to Date.new(2026, 11, 2) # before the test PI's iterations end: none of them is over
  end

  # A red dependency: the dependent task is in iteration 1, its predecessor in 2, and iteration 3 is free.
  def red_dependency(board)
    Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I3", status: 'open',
                    effective_date: Date.new(2026, 12, 11))
    first = board.task(iteration: 2)
    second = board.task(iteration: 1)
    IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
    second
  end

  def iteration3(board) = board.context.pi(PiBoardBacklogBoard::PI).iterations.last

  def show_fixes(board)
    request_to PiBoardProposalsController, :get, :show,
               params: { project_id: board.project.id, id: 'fixes', pi: PiBoardBacklogBoard::PI }
  end

  def show_plan(board)
    request_to PiBoardProposalsController, :get, :show,
               params: { project_id: board.project.id, id: 'plan', pi: PiBoardBacklogBoard::PI }
  end

  def apply(board, *moves)
    request_to PiBoardMovesController, :post, :create,
               params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, moves: moves }
  end

  def test_an_editor_sees_the_button_and_the_dialog
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select "#pi-side-plan_check .pi-proposals-open[data-url*='/proposals/fixes']", 1
      assert_select "#pi-side-plan_check .pi-proposals-open[data-url*='/proposals/plan']", text: 'Propose a plan'
      assert_select 'dialog#pi-board-proposals', 1
    end
  end

  def test_a_viewer_sees_no_button_and_may_not_ask
    with_backlog_board do |board|
      red_dependency(board)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }
      assert_select '.pi-proposals-open', 0
      assert_select 'dialog#pi-board-proposals', 0

      show_fixes(board)
      assert_response :forbidden
      show_plan(board)
      assert_response :forbidden
    end
  end

  def test_lists_a_ticked_move_per_red_dependency
    with_backlog_board do |board|
      second = red_dependency(board)

      show_fixes(board)

      assert_response :success
      assert_select '.pi-proposals__row', 1
      assert_select ".pi-proposals__tick[checked][data-id='#{second.id}'][data-iteration-id='#{iteration3(board).id}']", 1
      assert_select '.pi-proposals__row', text: /2026-PI4-I1 → 2026-PI4-I3/
      assert_select '.pi-proposals__row', text: /After #\d+ in 2026-PI4-I2/
    end
  end

  # A row names the task, its person, its move and the predecessor it has to follow; asking changes nothing.
  def test_a_row_names_the_task_its_person_the_move_and_the_reason_and_changes_nothing
    with_backlog_board do |board|
      anna = board.member
      second = red_dependency(board)
      second.reload.update!(assigned_to: anna, subject: 'Bake the bread')
      first = second.relations_to.sole.issue_from

      assert_no_difference 'Journal.count' do
        show_fixes(board)
      end

      assert_select ".pi-proposals__row[data-id='#{second.id}']" do
        assert_select "td a[href='/issues/#{second.id}']", text: "##{second.id}"
        assert_select 'td', text: /Bake the bread/
        assert_select 'td', text: anna.name
        assert_select 'td.pi-proposals__move', text: '2026-PI4-I1 → 2026-PI4-I3'
        assert_select 'td', text: "After ##{first.id} in 2026-PI4-I2."
      end
      assert_equal board.version(1).id, second.reload.fixed_version_id
    end
  end

  def test_a_row_without_room_has_no_checkbox
    with_backlog_board do |board|
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      show_fixes(board)

      assert_select '.pi-proposals__row--stuck', text: /No iteration in this PI has room/
      assert_select '.pi-proposals__tick', 0
    end
  end

  def test_nothing_to_fix
    with_backlog_board do |board|
      board.task(iteration: 1)

      show_fixes(board)

      assert_select '.nodata', text: /no red dependencies/
    end
  end

  def test_an_unknown_kind_is_not_found
    with_backlog_board do |board|
      request_to PiBoardProposalsController, :get, :show,
                 params: { project_id: board.project.id, id: 'other', pi: PiBoardBacklogBoard::PI }

      assert_response :not_found
    end
  end

  def test_apply_saves_each_move_through_redmine_and_reports_per_row
    with_backlog_board do |board|
      second = red_dependency(board)
      stale = board.task(iteration: 1)
      lock = stale.lock_version
      stale.reload.update!(subject: 'Changed meanwhile')

      apply(board, { id: second.id, iteration_id: iteration3(board).id, lock_version: second.lock_version },
            { id: stale.id, iteration_id: iteration3(board).id, lock_version: lock })

      assert_response :success
      results = response.parsed_body['results']
      assert_equal [[second.id, []], [stale.id, [I18n.t(:notice_issue_update_conflict)]]], results.map { |r| [r['id'], r['errors']] }
      assert_equal iteration3(board).id, second.reload.fixed_version_id
      assert_equal User.find(1), second.journals.last.user
      assert_equal board.version(1).id, stale.reload.fixed_version_id
    end
  end

  def test_apply_returns_redmine_refusals
    with_backlog_board do |board|
      second = red_dependency(board)
      Version.find(iteration3(board).id).update!(status: 'locked')

      apply(board, { id: second.id, iteration_id: iteration3(board).id, lock_version: second.lock_version })

      assert_equal [I18n.t(:text_pi_board_iteration_locked)], response.parsed_body['results'].sole['errors']
      assert_equal board.version(1).id, second.reload.fixed_version_id
    end
  end

  def test_a_viewer_may_not_apply
    with_backlog_board do |board|
      second = red_dependency(board)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      apply(board, { id: second.id, iteration_id: iteration3(board).id, lock_version: second.lock_version })

      assert_response :forbidden
      assert_equal board.version(1).id, second.reload.fixed_version_id
    end
  end

  def test_an_editor_without_redmine_permission_to_edit_the_issue_is_refused
    with_backlog_board do |board|
      second = red_dependency(board)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board, :edit_program_board).id

      apply(board, { id: second.id, iteration_id: iteration3(board).id, lock_version: second.lock_version })

      assert_response :success
      assert_not_empty response.parsed_body['results'].sole['errors']
      assert_equal board.version(1).id, second.reload.fixed_version_id
    end
  end

  def test_an_editor_may_apply
    with_backlog_board do |board|
      second = red_dependency(board)
      @request.session[:user_id] = board.user_with(*EDITOR).id

      apply(board, { id: second.id, iteration_id: iteration3(board).id, lock_version: second.lock_version })

      assert_equal [], response.parsed_body['results'].sole['errors']
      assert_equal iteration3(board).id, second.reload.fixed_version_id
    end
  end

  # Proposing a plan
  def test_the_plan_lists_a_ticked_move_per_unplanned_task
    with_backlog_board do |board|
      anna = board.member
      task = board.task(parent: board.feature, subject: 'Sign in', assignee: anna, estimate: 8)

      show_plan(board)

      assert_response :success
      assert_select ".pi-proposals__tick[checked][data-id='#{task.id}'][data-iteration-id='#{board.version(1).id}']", 1
      assert_select ".pi-proposals__tick[data-assignee-id]", 0
      assert_select '.pi-proposals__row', text: /Unplanned → 2026-PI4-I1/
      assert_select '.pi-proposals__row', text: /The first open iteration with room/
    end
  end

  def test_a_task_waiting_for_an_unplanned_predecessor_says_which_one
    with_backlog_board do |board|
      loose = board.task
      task = board.task(parent: board.feature)
      IssueRelation.create!(issue_from: loose, issue_to: task, relation_type: 'precedes')

      show_plan(board)

      assert_select ".pi-proposals__tick[data-id='#{task.id}']", 0
      assert_select '.pi-proposals__row', text: /Waits for ##{loose.id}, which has no iteration\./
    end
  end

  def test_no_unplanned_tasks
    with_backlog_board do |board|
      board.task(parent: board.feature, iteration: 1)

      show_plan(board)

      assert_select '.nodata', text: /no open tasks without an iteration/
    end
  end

  def test_apply_refuses_a_move_to_a_person_redmine_does_not_have
    with_backlog_board do |board|
      task = board.task(parent: board.feature, team: 'Alpha')

      apply(board, { id: task.id, iteration_id: board.version(2).id, assignee_id: '0', lock_version: task.lock_version })

      assert_equal [I18n.t(:text_pi_board_move_failed)], response.parsed_body['results'].sole['errors']
      assert_nil task.reload.fixed_version
    end
  end

  def test_apply_plans_and_assigns_a_task
    with_backlog_board do |board|
      anna = board.member
      task = board.task(parent: board.feature, team: 'Alpha')

      apply(board, { id: task.id, iteration_id: board.version(2).id, assignee_id: anna.id, lock_version: task.lock_version })

      assert_equal [], response.parsed_body['results'].sole['errors']
      task.reload
      assert_equal [board.version(2).id, anna.id, 'Alpha'], [task.fixed_version_id, task.assigned_to_id, task.custom_field_value(board.team_field)]
    end
  end
end
