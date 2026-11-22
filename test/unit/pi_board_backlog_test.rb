# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardBacklogTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def groups(board)
    board.backlog.groups.map { |group| [group.entry&.issue&.id, group.tasks.map(&:id)] }
  end

  def test_features_are_in_rank_order_each_with_its_unplanned_tasks_in_rank_order
    with_backlog_board do |board|
      second = board.feature(rank: 2000)
      first = board.feature(rank: 1000)
      slow = board.task(parent: first, rank: 2000)
      quick = board.task(parent: first, rank: 1000)
      other = board.task(parent: second)

      assert_equal [[first.id, [quick.id, slow.id]], [second.id, [other.id]]], groups(board)
    end
  end

  def test_tasks_with_an_iteration_and_closed_tasks_are_not_in_the_backlog
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1)
      board.task(parent: feature, closed: true)
      open = board.task(parent: feature)

      assert_equal [[feature.id, [open.id]]], groups(board)
    end
  end

  def test_a_feature_without_tasks_is_listed_with_an_empty_group
    with_backlog_board do |board|
      feature = board.feature

      assert_equal [[feature.id, []]], groups(board)
    end
  end

  def test_tasks_without_a_listed_feature_are_in_a_last_group
    with_backlog_board do |board|
      feature = board.feature
      loose = board.task
      own = board.task(parent: feature)

      assert_equal [[feature.id, [own.id]], [nil, [loose.id]]], groups(board)
    end
  end

  def test_spillover_features_are_listed_marked_with_their_pi
    with_backlog_board do |board|
      spill = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      board.task(parent: spill)

      group = board.backlog.groups.first

      assert_equal spill.id, group.entry.issue.id
      assert group.entry.spillover
      assert_equal PiBoardBacklogBoard::OTHER_PI, group.entry.pi_name
    end
  end

  def test_unranked_features_follow_the_ranked_ones_by_priority_then_number
    with_backlog_board do |board|
      low = board.feature(priority: 'Low')
      urgent = board.feature(priority: 'Urgent')
      normal = board.feature
      ranked = board.feature(rank: 5000, priority: 'Low')

      assert_equal [ranked, urgent, normal, low].map(&:id), groups(board).map(&:first)
    end
  end

  def test_without_a_rank_field_features_are_ordered_by_priority_then_number
    with_backlog_board(rank: false) do |board|
      low = board.feature(priority: 'Low')
      normal = board.feature

      assert_equal [normal, low].map(&:id), groups(board).map(&:first)
    end
  end

  def test_tasks_of_all_teams_share_one_backlog
    with_backlog_board do |board|
      feature = board.feature
      alpha = board.task(parent: feature, team: 'Alpha', rank: 3000)
      beta = board.task(parent: feature, team: 'Beta', rank: 1000)
      none = board.task(parent: feature, rank: 2000)

      assert_equal [[feature.id, [beta.id, none.id, alpha.id]]], groups(board)
    end
  end
end
