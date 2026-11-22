# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'

# PB-704: before a PI starts, the open tasks of the previous PI are listed in
# its backlog as expected spillovers, and moving one carries it over.
class ProgramBoardsExpectedSpilloversTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport

  NEXT_PI = '2026-PI5'
  BEFORE_START = Time.zone.local(2026, 11, 20)   # PI4 ends on 27 November, PI5 starts the day after

  def setup
    @request.session[:user_id] = 1
  end

  def next_pi(board)
    [Version.create!(project: board.project, name: "#{NEXT_PI}-I1", status: 'open', effective_date: Date.new(2026, 12, 11)),
     Version.create!(project: board.project, name: "#{NEXT_PI}-I2", status: 'open', effective_date: Date.new(2026, 12, 25))]
  end

  def spillover_ids
    board_data['cards'].values.select { |card| card['spillover'] }.pluck('id')
  end

  def group_of(feature)
    board_data['backlog']['groups'].find { |group| group['feature'] && group['feature']['id'] == feature.id }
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

      assert_includes group_of(feature)['cards'], open.id
      assert_equal "Expected spillover from #{board.version(2).name}", card_data(open)['spillover']
      none = board_data['backlog']['groups'].find { |group| group['feature'].nil? }
      assert_includes none['cards'], loose.id
      assert card_data(loose)['spillover']
      assert_nil card_data(done)
      assert_not_includes grid_card_ids, open.id, 'not on the grid of the new PI'
    end
  end

  def test_their_features_appear_in_the_feature_panel
    with_backlog_board do |board|
      next_pi(board)
      feature = board.feature(subject: 'Checkout')
      task = board.task(parent: feature, iteration: 2)

      show(board)

      assert_select panel('features'), ".pi-feature--spillover[data-feature-id='#{feature.id}'][data-task-ids='#{task.id}']"
    end
  end

  def test_nothing_is_expected_once_the_pi_has_started
    with_backlog_board do |board|
      next_pi(board)
      task = board.task(parent: board.feature, iteration: 2)

      show(board, at: Time.zone.local(2026, 11, 28))

      assert_nil card_data(task)
      assert_empty spillover_ids
    end
  end

  def test_they_count_in_no_load_and_no_plan_check_of_the_new_pi
    with_backlog_board do |board|
      next_pi(board)
      board.task(parent: board.feature, iteration: 2, estimate: 80)

      show(board)

      assert_empty cells_data.select { |cell| cell['load']['text'].include?('10 d') }
      assert_select panel('plan_check'), 'summary', text: /no findings/
    end
  end

  def test_moving_one_onto_an_iteration_of_the_new_pi_carries_it_over
    with_backlog_board do |board|
      first, = next_pi(board)
      task = board.task(parent: board.feature, iteration: 2, team: 'Alpha')

      assert_no_difference 'Issue.count' do
        travel_to(BEFORE_START) do
          request_to PiBoardCardPlacesController, :patch, :update, params: { project_id: board.project.id, pi: NEXT_PI, card_id: task.id, team_id: 'Alpha',
                                 iteration_id: first.id, lock_version: task.lock_version }
        end
      end

      assert_response :success
      assert_equal first, task.reload.fixed_version
      show(board)
      assert_empty spillover_ids
      assert_equal first.id.to_s, cell_of(task)['iteration_id']
    end
  end

  def test_the_refresh_notices_a_change_of_an_expected_spillover
    with_backlog_board do |board|
      next_pi(board)
      task = board.task(parent: board.feature, iteration: 2)
      show(board, action: :grid)
      version = board_data['version']

      Issue.where(id: task.id).update_all(status_id: IssueStatus.where(is_closed: true).first.id, lock_version: 5)

      travel_to(BEFORE_START) { get :grid, params: { project_id: board.project.id, pi: NEXT_PI, version: version } }
      assert_response :success
      assert_empty spillover_ids
    end
  end
end
