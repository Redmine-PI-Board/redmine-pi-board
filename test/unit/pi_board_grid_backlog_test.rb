# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardGridBacklogTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_columns_are_the_iterations_only
    with_backlog_board do |board|
      grid = board.grid

      assert_equal 2, grid.columns.size
      assert_nil grid.iterations.last
      assert_equal grid.columns, grid.iterations.compact
    end
  end

  def test_unplanned_tasks_make_no_no_team_row
    with_backlog_board do |board|
      board.task

      assert_not_includes board.grid.teams, nil
    end
  end

  def test_planned_tasks_without_a_team_make_the_no_team_row
    with_backlog_board do |board|
      board.task(iteration: 1)

      assert_includes board.grid.teams, nil
    end
  end

  def test_backlog_cards_are_the_unplanned_tasks_of_all_teams_in_rank_order
    with_backlog_board do |board|
      alpha = board.task(team: 'Alpha', rank: 3000)
      beta = board.task(team: 'Beta', rank: 1000)
      loose = board.task(rank: 2000)
      planned = board.task(iteration: 1)

      ids = board.grid.backlog_cards.map(&:id)

      assert_equal [beta, loose, alpha].map(&:id), ids
      assert_not_includes ids, planned.id
    end
  end

  def test_placed_cards_name_team_and_iteration_and_backlog_tasks_have_none
    with_backlog_board do |board|
      planned = board.task(iteration: 2, team: 'Beta')
      loose = board.task
      grid = board.grid

      placed = grid.placed_cards.to_h { |card, team, iteration| [card.id, [team&.name, iteration&.name]] }

      assert_equal ['Beta', "#{PiBoardBacklogBoard::PI}-I2"], placed[planned.id]
      assert_equal [nil, nil], placed[loose.id]
      assert_equal [planned.id, loose.id].sort, grid.all_cards.map(&:id).sort
    end
  end

  def test_stamp_changes_when_a_feature_changes
    with_backlog_board do |board|
      feature = board.feature
      before = board.grid.stamp

      feature.update!(subject: 'Renamed')

      assert_not_equal before, board.grid.stamp
    end
  end

  # PB-908: the stamp comes from aggregates; it still notices every kind of change.
  def test_stamp_notices_a_changed_a_moved_a_new_and_a_deleted_card
    with_backlog_board do |board|
      card = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Alpha')
      stamps = [board.grid.stamp]
      assert_equal stamps.last, board.grid.stamp, 'unchanged'

      card.reload.update!(subject: 'Changed')
      stamps << board.grid.stamp
      card.reload.update!(fixed_version: nil)  # into the PI backlog
      stamps << board.grid.stamp
      newcomer = board.task(iteration: 2, team: 'Alpha')
      stamps << board.grid.stamp
      newcomer.destroy
      stamps << board.grid.stamp
      IssueRelation.create!(issue_from: card, issue_to: other, relation_type: 'precedes')
      stamps << board.grid.stamp

      stamps.each_cons(2) { |before, after| assert_not_equal before, after }
      assert_equal stamps[2], stamps[4], 'back to the same cards, so the same stamp'
    end
  end
end
