# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'
require_relative '../support/pi_board_data_support'

# The plan check panel of the board.
class BoardPlanCheckTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport
  include PiBoardLaneStubs
  include PiBoardDataSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def test_the_board_shows_the_number_of_findings_and_lists_them
    with_backlog_board do |board|
      task = board.task(subject: 'Lonely task')

      get :show, params: params(board)

      assert_response :success
      assert_select 'details#pi-board-plan-check', 1
      assert_select '.pi-board-toolbar button#pi-board-findings', 1
      check = panel('plan_check')
      assert_select check, 'summary .pi-plan-check__count--findings', text: '4 findings'
      assert_select check, 'h4.pi-plan-check__check', text: 'Tasks without estimate (1)'
      assert_select check, "h4.pi-plan-check__check[data-kind=no_estimate][data-label='Tasks without estimate']", 1
      assert_equal %w[no_estimate no_assignee no_feature no_iteration],
                   check.css('h4.pi-plan-check__check').pluck('data-kind'), 'the checks come in a fixed order'
      assert_select check, "li.pi-plan-check__finding[data-issue-id='#{task.id}']", 4
      assert_select check, "li.pi-plan-check__finding a[href='/issues/#{task.id}']", text: "##{task.id}"
      assert_select check, 'li.pi-plan-check__finding', text: /Lonely task/
      assert_select check, 'li.pi-plan-check__finding button.pi-plan-check__show', 4
      assert_select "script[src*='pi_board_plan_check']", 1
    end
  end

  def test_the_plan_check_lists_the_red_and_orange_dependencies_and_leaves_blue_out
    with_backlog_board do |board|
      relate = ->(from, to) { IssueRelation.create!(issue_from: from, issue_to: to, relation_type: 'precedes') }
      relate.call(board.task(iteration: 2), board.task(iteration: 1, subject: 'Too early'))
      relate.call(board.task(iteration: 1), board.task(iteration: 1, subject: 'Same iteration'))
      relate.call(board.task(iteration: 1), board.task(iteration: 2, subject: 'In order'))

      get :show, params: params(board)

      check = panel('plan_check')
      kinds = check.css('h4.pi-plan-check__check').pluck('data-kind')
      assert_equal %w[dependency_red dependency_orange], kinds.grep(/\Adependency_/), 'red before orange, no blue'
      assert_select check, 'h4.pi-plan-check__check', text: "#{I18n.t(:label_pi_board_check_dependency_red)} (1)"
      assert_select check, 'h4.pi-plan-check__check', text: "#{I18n.t(:label_pi_board_check_dependency_orange)} (1)"
      assert_select check, 'li.pi-plan-check__finding', text: /Too early/
      assert_select check, 'li.pi-plan-check__finding', text: /Same iteration/
    end
  end

  def test_without_findings_the_panel_says_so
    with_backlog_board do |board|
      board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)

      get :show, params: params(board)

      assert_select panel('plan_check'), 'summary', text: /no findings/
      assert_select panel('plan_check'), 'li', 0
    end
  end

  def test_the_refresh_brings_the_panel_for_read_only_users_too
    with_backlog_board do |board|
      board.task
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      post :grid, params: params(board)

      assert_response :success
      assert_select panel('plan_check'), 'summary', text: /4 findings/
      assert_select panel('plan_check'), 'h4', 4
    end
  end

  def test_a_team_over_capacity_points_to_its_cell_and_a_person_only_in_the_people_view
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })
      PiBoardContext.any_instance.stubs(:people).returns([anna])
      over = PiBoardLoads::Load.new(days: 3, capacity: 2, unestimated: 0)
      PiBoardLoads.any_instance.stubs(:of_team_lanes).returns(over)
      PiBoardLoads.any_instance.stubs(:of_team).returns(over)
      PiBoardLoads.any_instance.stubs(:of_person).returns(over)
      iteration = board.version(1)

      post :grid, params: params(board, lanes: 'people')
      assert_select panel('plan_check'), "li[data-team-id='Alpha'][data-iteration-id='#{iteration.id}']", text: %r{Alpha in #{iteration.name}: 3 / 2 d}
      assert_select panel('plan_check'), "li[data-assignee-id='#{anna.id}'][data-iteration-id='#{iteration.id}'] button.pi-plan-check__show"

      post :grid, params: params(board, lanes: 'teams')
      assert_select panel('plan_check'), 'h4', text: /People over capacity/
      assert_select panel('plan_check'), 'li[data-assignee-id]', 0
    end
  end

  # The finding of a feature without tasks opens the feature's breakdown.
  def test_a_feature_without_tasks_offers_its_breakdown
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')

      post :grid, params: params(board)

      assert_response :success
      check = panel('plan_check')
      assert_select check, 'h4.pi-plan-check__check', text: 'PI-Features without tasks (1)'
      assert_select check, 'li.pi-plan-check__finding', text: /Gipfeli app/ do
        assert_select "button.pi-plan-check__breakdown[data-breakdown-url*='/features/#{feature.id}/breakdown']", 1
        assert_select 'button.pi-plan-check__show', 0
      end
    end
  end
end
