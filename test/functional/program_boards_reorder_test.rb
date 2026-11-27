# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_test_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsReorderTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardTestSupport

  def setup
    @request.session[:user_id] = 1
  end

  # Moves the issue into iteration 1 or 2 (nil: Unplanned) of the "No team" row,
  # before the card with after_id ('' puts it at the end; :none sends no position).
  def drop(board, issue, iteration: nil, after: :none)
    params = { project_id: board.project.id, card_id: issue.id, pi: board.pi.name, team_id: '',
               iteration_id: iteration ? board.iteration(iteration).id.to_s : '',
               lock_version: issue.lock_version }
    params[:after_id] = after.to_s unless after == :none
    request_to PiBoardCardPlacesController, :patch, :update, params: params
  end

  def test_reorder_saves_only_the_moved_card
    with_pi_board do |board|
      first = board.task(rank: 1000, iteration: 1)
      second = board.task(rank: 2000, iteration: 1)
      moved = board.task(rank: 3000, iteration: 1)
      untouched = [first, second].map(&:lock_version)

      drop(board, moved, iteration: 1, after: second.id)

      assert_response :success
      assert_equal 1500.0, board.rank(moved)
      assert_equal untouched, [first, second].map { |card| card.reload.lock_version }
      assert_equal [first, moved, second].map(&:id), board.cards(1).map(&:id)
    end
  end

  def test_card_moved_into_another_cell_keeps_the_dropped_position
    with_pi_board do |board|
      board.task(rank: 1000, iteration: 1)
      second = board.task(rank: 2000, iteration: 1)
      moved = board.task(rank: 9000)

      drop(board, moved, iteration: 1, after: second.id)

      assert_response :success
      assert_equal 1500.0, board.rank(moved)
      assert_equal board.version(1).id, moved.reload.fixed_version_id
      assert_equal 1, moved.journals.count
    end
  end

  def test_card_dropped_at_the_end_follows_the_last_one
    with_pi_board do |board|
      board.task(rank: 1000, iteration: 1)
      board.task(rank: 2000, iteration: 1)
      moved = board.task(rank: 9000)

      drop(board, moved, iteration: 1, after: '')

      assert_equal 3000.0, board.rank(moved)
    end
  end

  def test_cell_is_renumbered_when_no_gap_is_left
    with_pi_board do |board|
      first = board.task(rank: 1.0, iteration: 1)
      second = board.task(rank: 1.0005, iteration: 1)
      moved = board.task(rank: 5000, iteration: 1)

      drop(board, moved, iteration: 1, after: second.id)

      assert_response :success
      assert_equal [1000.0, 2000.0, 3000.0], [first, moved, second].map { |card| board.rank(card) }
    end
  end

  def test_a_card_dropped_behind_cards_without_a_rank_ranks_only_those_before_it
    with_pi_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 1)
      moved = board.task

      drop(board, moved, iteration: 1, after: second.id)

      assert_equal [1000.0, 2000.0, nil], [first, moved, second].map { |card| board.rank(card) }
      assert_equal 0, second.reload.journals.count
    end
  end

  def test_cards_without_a_rank_do_not_renumber_the_ranked_ones
    with_pi_board do |board|
      first = board.task(iteration: 1, rank: 1000)
      second = board.task(iteration: 1, rank: 2000)
      unranked = board.task(iteration: 1)
      moved = board.task

      drop(board, moved, iteration: 1, after: second.id)

      assert_equal [1000.0, 1500.0, 2000.0, nil], [first, moved, second, unranked].map { |card| board.rank(card) }
      assert_equal [0, 0, 0], [first, second, unranked].map { |card| card.reload.journals.count }
    end
  end

  def test_position_is_ignored_without_a_rank_field
    with_pi_board(rank: false) do |board|
      second = board.task(iteration: 1)
      moved = board.task

      drop(board, moved, iteration: 1, after: second.id)

      assert_response :success
      assert_equal board.version(1).id, moved.reload.fixed_version_id
    end
  end

  def test_card_shows_its_priority_only_when_it_differs_from_the_default
    with_pi_board do |board|
      high = board.task(priority: 'High')
      normal = board.task(priority: 'Normal')

      get :show, params: { project_id: board.project.id, pi: board.pi.name }

      assert_equal 'High', card_data(high)['priority']
      assert_nil card_data(normal)['priority']
    end
  end
end
