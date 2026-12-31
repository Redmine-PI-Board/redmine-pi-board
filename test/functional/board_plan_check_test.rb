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

  def test_the_board_brings_the_findings_of_every_check
    with_backlog_board do |board|
      task = board.task(subject: 'Lonely task')

      get :show, params: params(board)

      assert_response :success
      assert_select 'details#pi-board-plan-check', 1
      assert_select '.pi-board-toolbar button#pi-board-findings', 1
      assert_equal %w[no_estimate no_assignee no_feature no_iteration].index_with { [[task.id, 'Lonely task']] }, findings
      assert_equal %w[no_estimate no_assignee no_feature no_iteration], findings.keys, 'the checks come in a fixed order'
      assert_includes board_data['texts']['checks'], ['no_estimate', 'Tasks without estimate']
      assert_equal({ 'one' => '1 finding', 'other' => '%{count} findings' }, board_data['texts']['plan_check_count'])
      assert_select "script[src*='pi_board_plan_check']", 1
    end
  end

  def test_the_plan_check_lists_the_red_and_orange_dependencies_and_leaves_blue_out
    with_backlog_board do |board|
      relate = ->(from, to) { IssueRelation.create!(issue_from: from, issue_to: to, relation_type: 'precedes') }
      relate.call(board.task(iteration: 2), too_early = board.task(iteration: 1))
      relate.call(board.task(iteration: 1), same_iteration = board.task(iteration: 1))
      relate.call(board.task(iteration: 1), board.task(iteration: 2, subject: 'In order'))

      get :show, params: params(board)

      listed = findings.select { |kind, _| kind.start_with?('dependency_') }
      assert_equal %w[dependency_red dependency_orange], listed.keys, 'red before orange, no blue'
      assert_equal([[too_early.id], [same_iteration.id]], listed.values.map { |found| found.map(&:first) })
    end
  end

  def test_a_complete_plan_has_no_findings
    with_backlog_board do |board|
      board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)

      get :show, params: params(board)

      assert_empty findings
    end
  end

  def test_the_refresh_brings_the_findings_for_read_only_users_too
    with_backlog_board do |board|
      board.task
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      post :grid, params: params(board)

      assert_response :success
      assert_equal 4, findings.size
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
      alpha_over = board_data['plan_check'].find { |finding| finding['target'] == { 'team_id' => 'Alpha', 'iteration_id' => iteration.id } }
      assert_equal ['team_over', "Alpha in #{iteration.name}: 3 / 2 d"], alpha_over.values_at('kind', 'text')
      assert_includes board_data['plan_check'].pluck('kind', 'target'), ['person_over', { 'assignee_id' => anna.id, 'iteration_id' => iteration.id }]

      post :grid, params: params(board, lanes: 'teams')
      assert_equal [nil], board_data['plan_check'].select { |finding| finding['kind'] == 'person_over' }.pluck('target').uniq
    end
  end

  # Without them "0 / 0 d" would not say what is wrong.
  def test_a_load_over_the_capacity_names_the_tasks_without_an_estimate
    with_backlog_board do |board|
      alpha, = board.context.teams
      anna = board.member
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })
      PiBoardContext.any_instance.stubs(:people).returns([anna])
      PiBoardCapacity.create!(user: anna, version: board.version(1), days: 0)
      board.task(iteration: 1, team: 'Alpha', assignee: anna)

      post :grid, params: params(board, lanes: 'people')

      over = findings.slice('team_over', 'person_over').transform_values { |found| found.map(&:last) }
      name = board.version(1).name
      assert_equal({ 'team_over' => ["Alpha in #{name}: 0 / 0 d, 1 unestimated"],
                     'person_over' => ["#{anna.name} in #{name}: 0 / 0 d, 1 unestimated"] }, over)
    end
  end

  # It names the feature, whose breakdown the browser offers there, and no place on the board.
  def test_a_feature_without_tasks_is_a_finding
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')

      post :grid, params: params(board)

      assert_response :success
      assert_equal [{ 'kind' => 'no_tasks', 'id' => feature.id, 'text' => 'Gipfeli app' }], board_data['plan_check']
    end
  end
end
