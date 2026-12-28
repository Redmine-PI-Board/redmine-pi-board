# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

class PiBoardGridTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def test_columns_are_the_iterations_only
    with_backlog_board do |board|
      grid = board.grid

      assert_equal [board.version(1), board.version(2)], grid.columns.map(&:record)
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
      before = board.grid.stamp_parts

      feature.update!(subject: 'Renamed')

      assert_not_equal before, board.grid.stamp_parts
    end
  end

  # The stamp comes from aggregates; it still notices every kind of change.
  def test_stamp_notices_a_changed_a_moved_a_new_and_a_deleted_card
    with_backlog_board do |board|
      card = board.task(iteration: 1, team: 'Alpha')
      other = board.task(iteration: 1, team: 'Alpha')
      stamps = [board.grid.stamp_parts]
      assert_equal stamps.last, board.grid.stamp_parts, 'unchanged'

      card.reload.update!(subject: 'Changed')
      stamps << board.grid.stamp_parts
      card.reload.update!(fixed_version: nil)  # into the PI backlog
      stamps << board.grid.stamp_parts
      newcomer = board.task(iteration: 2, team: 'Alpha')
      stamps << board.grid.stamp_parts
      newcomer.destroy
      stamps << board.grid.stamp_parts
      IssueRelation.create!(issue_from: card, issue_to: other, relation_type: 'precedes')
      stamps << board.grid.stamp_parts

      stamps.each_cons(2) { |before, after| assert_not_equal before, after }
      assert_equal stamps[2], stamps[4], 'back to the same cards, so the same stamp'
    end
  end

  # A request keeps Rails' query cache for all of its run, and the change of
  # another request leaves it as it is: asked twice, the grid still reads anew.
  def test_the_versions_of_cards_now_are_read_past_the_query_cache
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      other = board.task(iteration: 1)
      grid = board.grid

      ActiveRecord::Base.cache do
        before = grid.versions_now([task.id])
        assert_equal [task.id], before.keys
        assert_equal grid.versions[:cards].slice(task.id), before
        ActiveRecord::Base.uncached(dirties: false) { Issue.find(task.id).update!(subject: 'Renamed') }

        assert_not_equal before, grid.versions_now([task.id])
        assert_equal [other.id], grid.versions_now([other.id]).keys
      end
    end
  end

  def test_cards_are_in_rank_order
    with_backlog_board do |board|
      third = board.task(rank: 3000)
      first = board.task(rank: 1000)
      second = board.task(rank: 2000)

      assert_equal [first, second, third].map(&:id), board.cards.map(&:id)
    end
  end

  def test_cards_without_a_rank_follow_by_priority_then_number
    with_backlog_board do |board|
      low = board.task(priority: 'Low')
      urgent = board.task(priority: 'Urgent')
      ranked = board.task(rank: 5000, priority: 'Low')
      first_normal = board.task
      second_normal = board.task

      assert_equal [ranked, urgent, first_normal, second_normal, low].map(&:id), board.cards.map(&:id)
    end
  end

  def test_without_a_rank_field_cards_are_ordered_by_priority_then_number
    with_backlog_board(rank: false) do |board|
      low = board.task(priority: 'Low')
      urgent = board.task(priority: 'Urgent')
      normal = board.task

      assert_equal [urgent, normal, low].map(&:id), board.cards.map(&:id)
    end
  end
end
