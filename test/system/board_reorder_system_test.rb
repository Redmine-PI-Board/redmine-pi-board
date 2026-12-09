# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The order of the cards in a cell: shown by rank, changed by drag and drop.
class BoardReorderSystemTest < PiBoardSystemCase
  def test_a_card_dragged_within_its_cell_takes_its_new_place_and_only_it_is_saved
    with_backlog_board do |board|
      first, second, third = [1000, 2000, 3000].map { |rank| board.task(iteration: 1, team: 'Alpha', rank: rank) }
      untouched = [first, second].map(&:lock_version)
      open_board(board)
      assert_equal [first, second, third].map(&:id), card_ids(board, 1)

      drop_before(third, second)

      assert_no_selector '.pi-card--saving'
      assert_equal [first, third, second].map(&:id), card_ids(board, 1)
      assert_equal 1500.0, board.rank(third)
      assert_equal untouched, [first, second].map { |task| task.reload.lock_version }
      reload_board
      assert_equal [first, third, second].map(&:id), card_ids(board, 1)
    end
  end

  def test_a_card_dropped_into_another_cell_stays_where_it_was_dropped
    with_backlog_board do |board|
      first, second = [1000, 2000].map { |rank| board.task(iteration: 1, team: 'Alpha', rank: rank) }
      moved = board.task(iteration: 2, team: 'Alpha', rank: 500)
      open_board(board)

      drop_before(moved, second)

      assert_no_selector '.pi-card--saving'
      assert_equal board.version(1).id, moved.reload.fixed_version_id
      assert_equal 1500.0, board.rank(moved)
      reload_board
      assert_equal [first, moved, second].map(&:id), card_ids(board, 1)
    end
  end

  # Without a rank field the cards keep the order of priority and number: a drop within the cell changes nothing.
  def test_without_a_rank_field_a_card_keeps_its_place_in_its_cell
    with_backlog_board(rank: false) do |board|
      first = board.task(iteration: 1, team: 'Alpha')
      second = board.task(iteration: 1, team: 'Alpha')
      open_board(board)

      drop_before(second, first)

      # A save would mark the card at once, in the drop itself.
      assert_no_selector '.pi-card--saving', wait: 0
      assert_equal [first, second].map(&:id), card_ids(board, 1)
      assert_equal second.lock_version, second.reload.lock_version
    end
  end

  private

  # Draws the board anew from the server.
  def reload_board
    visit page.current_url
    assert_selector '#pi-board .pi-board__corner'
  end

  # The cards of team Alpha in iteration 1 or 2, top to bottom.
  def card_ids(board, iteration)
    all("#pi-board .pi-cell[data-team-id='Alpha'][data-iteration-id='#{board.version(iteration).id}'] .pi-card")
      .map { |card| card['data-issue-id'].to_i }
  end

  # Drags the card of a task onto the upper left corner of another card, which puts it before that card.
  def drop_before(task, other) = drag(task, card(other), near: card(other))
end
