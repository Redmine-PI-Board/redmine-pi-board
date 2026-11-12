require_relative '../support/pi_board_backlog_board'

# PB-704: before a PI starts, the open tasks of the previous PI are listed in
# its backlog as expected spillovers, and moving one carries it over.
class ProgramBoardsExpectedSpilloversTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  NEXT_PI = '2026-PI5'.freeze
  BEFORE_START = Time.zone.local(2026, 11, 20)   # PI4 ends on 27 November, PI5 starts the day after

  def setup
    @request.session[:user_id] = 1
  end

  def next_pi(board)
    [Version.create!(project: board.project, name: "#{NEXT_PI}-I1", status: 'open', effective_date: Date.new(2026, 12, 11)),
     Version.create!(project: board.project, name: "#{NEXT_PI}-I2", status: 'open', effective_date: Date.new(2026, 12, 25))]
  end

  def show(board, at: BEFORE_START, action: :show, pi: NEXT_PI)
    travel_to(at) { get action, params: { project_id: board.project.id, pi: pi } }
    assert_response :success
  end

  def test_open_tasks_of_the_previous_pi_are_listed_under_their_feature_and_marked
    with_backlog_board do |board|
      next_pi(board)
      feature = board.feature(subject: 'Checkout')
      open = board.task(parent: feature, subject: 'Pay by card', iteration: 2, team: 'Alpha')
      done = board.task(parent: feature, iteration: 2, closed: true)
      loose = board.task(subject: 'Loose end', iteration: 1)

      show(board)

      assert_select ".pi-backlog__feature[data-feature-id='#{feature.id}'] .pi-card--expected-spillover[data-issue-id='#{open.id}']" do
        assert_select '.pi-card__spillover', text: "Expected spillover from #{board.version(2).name}"
      end
      assert_select '.pi-backlog__feature--none .pi-card--expected-spillover[data-issue-id=?]', loose.id.to_s
      assert_select ".pi-card[data-issue-id='#{done.id}']", 0
      assert_select ".pi-board__team ~ .pi-cell .pi-card[data-issue-id='#{open.id}']", 0, 'not on the grid of the new PI'
    end
  end

  def test_their_features_appear_in_the_feature_panel
    with_backlog_board do |board|
      next_pi(board)
      feature = board.feature(subject: 'Checkout')
      task = board.task(parent: feature, iteration: 2)

      show(board)

      assert_select "#pi-board-features .pi-feature--spillover[data-feature-id='#{feature.id}'][data-task-ids='#{task.id}']"
    end
  end

  def test_nothing_is_expected_once_the_pi_has_started
    with_backlog_board do |board|
      next_pi(board)
      task = board.task(parent: board.feature, iteration: 2)

      show(board, at: Time.zone.local(2026, 11, 28))

      assert_select ".pi-card[data-issue-id='#{task.id}']", 0
      assert_select '.pi-card--expected-spillover', 0
    end
  end

  def test_they_count_in_no_load_and_no_plan_check_of_the_new_pi
    with_backlog_board do |board|
      next_pi(board)
      board.task(parent: board.feature, iteration: 2, estimate: 80)

      show(board)

      assert_select '.pi-cell__load', text: /10 d/, count: 0
      assert_select '#pi-board-plan-check summary', text: /no findings/
    end
  end

  def test_moving_one_onto_an_iteration_of_the_new_pi_carries_it_over
    with_backlog_board do |board|
      first, = next_pi(board)
      task = board.task(parent: board.feature, iteration: 2, team: 'Alpha')

      assert_no_difference 'Issue.count' do
        travel_to(BEFORE_START) do
          patch :move, params: { project_id: board.project.id, pi: NEXT_PI, issue_id: task.id, team_id: 'Alpha',
                                 iteration_id: first.id, lock_version: task.lock_version }
        end
      end

      assert_response :success
      assert_equal first, task.reload.fixed_version
      show(board)
      assert_select '.pi-card--expected-spillover', 0
      assert_select ".pi-cell[data-iteration-id='#{first.id}'] .pi-card[data-issue-id='#{task.id}']"
    end
  end

  def test_the_refresh_notices_a_change_of_an_expected_spillover
    with_backlog_board do |board|
      next_pi(board)
      task = board.task(parent: board.feature, iteration: 2)
      show(board, action: :grid)
      stamp = response.headers['X-Pi-Board-Stamp']

      Issue.where(id: task.id).update_all(status_id: IssueStatus.where(is_closed: true).first.id, lock_version: 5)

      travel_to(BEFORE_START) { get :grid, params: { project_id: board.project.id, pi: NEXT_PI, stamp: stamp } }
      assert_response :success
      assert_select '.pi-card--expected-spillover', 0
    end
  end
end
