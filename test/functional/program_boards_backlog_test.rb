# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'

class ProgramBoardsBacklogTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def show(board)
    get :show, params: params(board)
    assert_response :success
  end

  def feature_ids
    backlog_groups.filter_map { |group| group['feature']&.fetch('id') }
  end

  def backlog_groups
    board_data['backlog']['groups']
  end

  def group_of(feature)
    backlog_groups.find { |group| group['feature'] && group['feature']['id'] == feature.id }
  end

  # --- the backlog replaces the unplanned column ---

  def test_the_board_has_no_unplanned_column_but_a_backlog
    with_backlog_board do |board|
      board.task

      show(board)

      assert_equal 2, board_data['columns'].size
      assert_not_includes board_data['columns'].pluck('name'), I18n.t(:label_pi_board_unplanned)
      assert_select "#pi-board[style*='--pi-board-columns: 2']", 1
      assert board_data['backlog']
    end
  end

  def test_backlog_lists_features_in_rank_order_with_priority_and_unplanned_tasks
    with_backlog_board do |board|
      second = board.feature(rank: 2000, priority: 'High')
      first = board.feature(rank: 1000)
      task = board.task(parent: first)

      show(board)

      assert_equal [first.id, second.id], feature_ids
      assert_equal 'High', group_of(second)['feature']['priority']
      assert_equal [task.id], group_of(first)['cards']
      assert_empty group_of(second)['cards']
      assert card_data(task)
    end
  end

  def test_planned_tasks_stay_on_the_grid
    with_backlog_board do |board|
      planned = board.task(parent: board.feature, iteration: 1)

      show(board)

      assert_not_includes backlog_card_ids, planned.id
      assert_includes grid_card_ids, planned.id
    end
  end

  def test_tasks_without_a_feature_are_in_a_last_group
    with_backlog_board do |board|
      board.feature
      loose = board.task

      show(board)

      assert_nil backlog_groups.last['feature']
      assert_equal [loose.id], backlog_groups.last['cards']
    end
  end

  def test_spillovers_are_marked_with_their_pi
    with_backlog_board do |board|
      spill = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      board.task(parent: spill)

      show(board)

      assert group_of(spill)['feature']['spillover']
      assert_equal PiBoardBacklogBoard::OTHER_PI, group_of(spill)['feature']['pi']
    end
  end

  def test_the_refreshed_grid_carries_the_backlog
    with_backlog_board do |board|
      feature = board.feature

      get :grid, params: params(board)

      assert_response :success
      assert_equal [feature.id], feature_ids
    end
  end

  # --- who may drag what ---

  def test_editors_can_drag_features_when_a_rank_field_is_set
    with_backlog_board do |board|
      feature = board.feature

      show(board)

      assert_equal "/projects/#{board.project.identifier}/program_board/features/#{feature.id}", group_of(feature)['feature']['rank_url']
      assert board_data['editable']
    end
  end

  def test_features_are_not_draggable_without_a_rank_field
    with_backlog_board(rank: false) do |board|
      feature = board.feature

      show(board)

      assert_nil group_of(feature)['feature']['rank_url']
    end
  end

  def test_read_only_users_cannot_drag_or_drop
    with_backlog_board do |board|
      feature = board.feature
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      show(board)

      assert_nil group_of(feature)['feature']['rank_url']
      assert_not board_data['editable']
    end
  end

  # --- dropping a card on the backlog ---

  def drop_on_backlog(board, task, extra = {})
    request_to PiBoardCardPlacesController, :patch, :update, params: params(board, { card_id: task.id, backlog: '1', lock_version: task.lock_version }.merge(extra))
  end

  def test_dropping_a_planned_card_on_the_backlog_removes_the_iteration_and_keeps_assignee_and_team
    with_backlog_board do |board|
      member = board.member
      task = board.task(iteration: 1, assignee: member, team: 'Alpha')

      drop_on_backlog(board, task)

      assert_response :success
      task.reload
      assert_nil task.fixed_version_id
      assert_equal member.id, task.assigned_to_id
      assert_equal 'Alpha', task.custom_field_value(board.team_field)
      assert_equal 1, task.journals.count
    end
  end

  def test_dropping_an_unplanned_card_on_the_backlog_changes_nothing
    with_backlog_board do |board|
      task = board.task

      drop_on_backlog(board, task)

      assert_response :success
      assert_equal 0, task.reload.journals.count
    end
  end

  def test_dropping_on_the_backlog_needs_the_edit_permission
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      drop_on_backlog(board, task)

      assert_response :forbidden
      assert_equal board.version(1).id, task.reload.fixed_version_id
    end
  end

  def test_dropping_on_the_backlog_refuses_a_changed_issue
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      drop_on_backlog(board, task, lock_version: task.lock_version + 1)

      assert_response :conflict
      assert_equal board.version(1).id, task.reload.fixed_version_id
    end
  end

  # --- reordering the features ---

  def rank_feature(board, feature, after: '', lock_version: feature.lock_version)
    request_to PiBoardFeaturesController, :patch, :update, params: params(board, id: feature.id, after_id: after.to_s, lock_version: lock_version)
  end

  def test_reordering_saves_only_the_moved_feature_between_its_new_neighbours
    with_backlog_board do |board|
      first = board.feature(rank: 1000)
      second = board.feature(rank: 2000)
      moved = board.feature(rank: 3000)
      untouched = [first, second].map(&:lock_version)

      rank_feature(board, moved, after: second.id)

      assert_response :success
      assert_equal 1500.0, board.rank(moved)
      assert_equal untouched, [first, second].map { |feature| feature.reload.lock_version }
      assert_equal 1, moved.reload.journals.count
    end
  end

  def test_a_feature_dropped_at_the_end_follows_the_last_one
    with_backlog_board do |board|
      board.feature(rank: 1000)
      board.feature(rank: 2000)
      moved = board.feature(rank: 9000)

      rank_feature(board, moved)

      assert_equal 3000.0, board.rank(moved)
    end
  end

  def test_ranks_are_renumbered_when_no_gap_is_left
    with_backlog_board do |board|
      first = board.feature(rank: 1.0)
      second = board.feature(rank: 1.0005)
      moved = board.feature(rank: 5000)

      rank_feature(board, moved, after: second.id)

      assert_response :success
      assert_equal [1000.0, 2000.0, 3000.0], [first, moved, second].map { |feature| board.rank(feature) }
    end
  end

  def test_a_feature_move_writes_only_that_feature_never_one_of_another_pi
    with_backlog_board do |board|
      alpha = board.feature(rank: 1000)
      spill = board.feature(rank: 1500, pi: PiBoardBacklogBoard::OTHER_PI)
      board.task(parent: spill)
      beta = board.feature(rank: 2000)
      moved = board.feature(rank: 3000)
      created = board.feature
      others = [alpha, spill, beta, created]
      journals = others.map { |feature| feature.journals.count }

      rank_feature(board, moved, after: alpha.id)

      assert_response :success
      assert_equal 0.0, board.rank(moved)
      assert_equal [1000.0, 1500.0, 2000.0, nil], others.map { |feature| board.rank(feature) }
      assert_equal journals, others.map { |feature| feature.journals.count }
    end
  end

  def test_a_feature_dropped_before_a_spillover_goes_before_the_next_own_feature
    with_backlog_board do |board|
      board.feature(rank: 1000)
      spill = board.feature(rank: 1500, pi: PiBoardBacklogBoard::OTHER_PI)
      board.task(parent: spill)
      board.feature(rank: 3000)
      moved = board.feature(rank: 5000)

      rank_feature(board, moved, after: spill.id)

      assert_response :success
      assert_equal 2000.0, board.rank(moved)
      assert_equal 1500.0, board.rank(spill)
    end
  end

  def test_a_spillover_feature_cannot_be_reordered_in_another_pi
    with_backlog_board do |board|
      own = board.feature(rank: 1000)
      spill = board.feature(rank: 5000, pi: PiBoardBacklogBoard::OTHER_PI)
      board.task(parent: spill)
      journals = spill.journals.count

      show(board)
      assert_nil group_of(spill)['feature']['rank_url']

      rank_feature(board, spill, after: own.id)

      assert_response :not_found
      assert_equal 5000.0, board.rank(spill)
      assert_equal journals, spill.journals.count
    end
  end

  def test_the_new_order_shows_in_the_backlog
    with_backlog_board do |board|
      first = board.feature(rank: 1000)
      moved = board.feature(rank: 2000)

      rank_feature(board, moved, after: first.id)
      show(board)

      assert_equal [moved.id, first.id], feature_ids
    end
  end

  def test_reordering_needs_a_rank_field
    with_backlog_board(rank: false) do |board|
      feature = board.feature

      rank_feature(board, feature)

      assert_response :not_found
    end
  end

  def test_reordering_needs_the_edit_permission
    with_backlog_board do |board|
      feature = board.feature(rank: 1000)
      @request.session[:user_id] = board.user_with(:view_issues, :view_program_board).id

      rank_feature(board, feature)

      assert_response :forbidden
      assert_equal 1000.0, board.rank(feature)
    end
  end

  def test_reordering_refuses_a_changed_feature
    with_backlog_board do |board|
      feature = board.feature(rank: 1000)

      rank_feature(board, feature, lock_version: feature.lock_version + 1)

      assert_response :conflict
      assert_equal 1000.0, board.rank(feature)
    end
  end

  def test_the_grid_stamp_changes_when_a_feature_is_reordered
    with_backlog_board do |board|
      first = board.feature(rank: 1000)
      moved = board.feature(rank: 2000)
      get :grid, params: params(board)
      version = board_data['version']

      rank_feature(board, moved, after: first.id)
      get :grid, params: params(board, version: version)

      assert_response :success
      assert_not_equal version, board_data['version']
    end
  end
end
