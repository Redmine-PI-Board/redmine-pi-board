# frozen_string_literal: true

require_relative '../test_helper'

class PiBoardRankingTest < ActiveSupport::TestCase
  Card = Struct.new(:id, :rank)
  RANK = ->(card) { card.rank }

  def plan(moved, cards, after_id = nil)
    PiBoardRanking.plan(moved, cards, after_id, RANK).map { |card, rank| [card.id, rank] }
  end

  def test_first_card_of_an_empty_cell
    assert_equal [[9, 1000.0]], plan(Card.new(9), [])
  end

  def test_card_at_the_end_follows_the_last_one
    assert_equal [[9, 3000.0]], plan(Card.new(9), [Card.new(1, 1000.0), Card.new(2, 2000.0)])
  end

  def test_card_at_the_start_goes_before_the_first_one
    assert_equal [[9, 0.0]], plan(Card.new(9), [Card.new(1, 1000.0), Card.new(2, 2000.0)], 1)
  end

  def test_card_between_two_cards_gets_the_middle_rank_and_nothing_else_is_written
    assert_equal [[9, 1500.0]], plan(Card.new(9), [Card.new(1, 1000.0), Card.new(2, 2000.0)], 2)
  end

  def test_unknown_neighbour_means_the_end
    assert_equal [[9, 2000.0]], plan(Card.new(9), [Card.new(1, 1000.0)], 77)
  end

  def test_cell_is_renumbered_when_no_gap_is_left
    cards = [Card.new(1, 1.0), Card.new(2, 1.0005)]

    assert_equal [[9, 2000.0], [1, 1000.0], [2, 3000.0]], plan(Card.new(9), cards, 2)
  end

  def test_cards_without_a_rank_force_no_renumbering
    cards = [Card.new(1, 1000.0), Card.new(2, 2000.0), Card.new(3, nil), Card.new(4, nil)]

    assert_equal [[9, 1500.0]], plan(Card.new(9), cards, 2)
  end

  def test_card_at_the_start_with_unranked_cards_writes_only_the_card
    assert_equal [[9, 0.0]], plan(Card.new(9), [Card.new(1, 1000.0), Card.new(3, nil)], 1)
  end

  def test_card_before_the_first_unranked_one_follows_the_last_ranked_one
    cards = [Card.new(1, 1000.0), Card.new(3, nil), Card.new(4, nil)]

    assert_equal [[9, 2000.0]], plan(Card.new(9), cards, 3)
  end

  def test_card_before_unranked_cards_only_gets_the_first_rank_if_none_is_ranked
    assert_equal [[9, 1000.0]], plan(Card.new(9), [Card.new(1, nil), Card.new(2, nil)], 1)
  end

  def test_card_behind_unranked_cards_ranks_only_those_before_it
    cards = [Card.new(1, 1000.0), Card.new(3, nil), Card.new(4, nil), Card.new(5, nil)]

    assert_equal [[9, 4000.0], [3, 2000.0], [4, 3000.0]], plan(Card.new(9), cards, 5)
  end

  def test_card_at_the_end_behind_unranked_cards_ranks_them_all
    assert_equal [[9, 3000.0], [1, 1000.0], [2, 2000.0]], plan(Card.new(9), [Card.new(1, nil), Card.new(2, nil)])
  end

  def test_renumbering_leaves_unranked_cards_alone
    cards = [Card.new(1, 1.0), Card.new(2, 1.0005), Card.new(3, nil)]

    assert_equal [[9, 2000.0], [1, 1000.0], [2, 3000.0]], plan(Card.new(9), cards, 2)
  end

  def test_renumbering_leaves_cards_alone_whose_rank_stays
    cards = [Card.new(1, 1000.0), Card.new(2, 1000.0001)]

    assert_equal [[9, 2000.0], [2, 3000.0]], plan(Card.new(9), cards, 2)
  end
end
