require_relative '../support/pi_board_backlog_board'

class PiBoardOrderTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def order(board, issues)
    context = board.context
    issues.sort_by { |issue| PiBoardOrder.key(context, issue) }.map(&:id)
  end

  def test_ranked_issues_come_first_in_rank_order
    with_backlog_board do |board|
      late = board.feature(rank: 3000)
      early = board.feature(rank: 1000)
      unranked = board.feature(priority: 'Immediate')

      assert_equal [early, late, unranked].map(&:id), order(board, [unranked, late, early])
    end
  end

  def test_unranked_issues_follow_by_priority_then_number
    with_backlog_board do |board|
      low = board.feature(priority: 'Low')
      urgent = board.feature(priority: 'Urgent')
      first = board.feature
      second = board.feature

      assert_equal [urgent, first, second, low].map(&:id), order(board, [low, second, first, urgent])
    end
  end

  def test_without_a_rank_field_only_priority_and_number_count
    with_backlog_board(rank: false) do |board|
      low = board.feature(priority: 'Low')
      normal = board.feature

      assert_equal [normal, low].map(&:id), order(board, [low, normal])
    end
  end
end
