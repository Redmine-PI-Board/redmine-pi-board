# frozen_string_literal: true

require_relative '../support/pi_board_test_board'

class PiBoardGridOrderTest < ActiveSupport::TestCase
  include PiBoardTestSupport

  def test_cards_are_in_rank_order
    with_pi_board do |board|
      third = board.task(rank: 3000)
      first = board.task(rank: 1000)
      second = board.task(rank: 2000)

      assert_equal [first, second, third].map(&:id), board.cards.map(&:id)
    end
  end

  def test_cards_without_a_rank_follow_by_priority_then_number
    with_pi_board do |board|
      low = board.task(priority: 'Low')
      urgent = board.task(priority: 'Urgent')
      ranked = board.task(rank: 5000, priority: 'Low')
      first_normal = board.task
      second_normal = board.task

      assert_equal [ranked, urgent, first_normal, second_normal, low].map(&:id), board.cards.map(&:id)
    end
  end

  def test_without_a_rank_field_cards_are_ordered_by_priority_then_number
    with_pi_board(rank: false) do |board|
      low = board.task(priority: 'Low')
      urgent = board.task(priority: 'Urgent')
      normal = board.task

      assert_equal [urgent, normal, low].map(&:id), board.cards.map(&:id)
    end
  end
end
