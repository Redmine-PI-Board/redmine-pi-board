# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_lane_stubs'

class PiBoardGridLanesTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport
  include PiBoardLaneStubs

  def teams(board)
    board.context.teams
  end

  def first_iteration(board)
    board.grid.columns.first
  end

  def lanes_of(board, everyone: false)
    board.grid.lane_groups(everyone: everyone).to_h { |group| [group.team&.id, group.lanes.map { |lane| lane.principal&.id }] }
  end

  def test_a_group_per_team_with_a_lane_per_member
    with_backlog_board do |board|
      alpha, = teams(board)
      anna = board.member
      stub_person_lanes(members: { alpha => [anna] })

      groups = lanes_of(board)

      assert_equal [anna.id], groups['Alpha']
      assert_empty groups['Beta']
      assert_not groups.key?(nil)
    end
  end

  def test_the_unassigned_lane_appears_only_in_a_team_with_cards_without_assignee
    with_backlog_board do |board|
      alpha, = teams(board)
      anna = board.member
      board.task(iteration: 1, team: 'Alpha')
      board.task(team: 'Beta')
      stub_person_lanes(members: { alpha => [anna] })

      groups = lanes_of(board)

      assert_equal [anna.id, nil], groups['Alpha']
      assert_empty groups['Beta'], 'a task of the PI backlog is on no lane'
    end
  end

  def test_a_person_without_a_team_has_a_lane_only_while_cards_of_the_iterations_are_assigned_to_them
    with_backlog_board do |board|
      bob = board.member
      carl = board.member
      dora = board.member
      board.task(iteration: 1, assignee: bob)
      board.task(assignee: dora)
      stub_person_lanes(members: { nil => [bob, carl, dora] })

      assert_equal [bob.id], lanes_of(board)[nil], 'a task of the PI backlog is no work on a lane'
    end
  end

  def test_the_no_team_group_is_left_out_while_it_has_no_lane
    with_backlog_board do |board|
      stub_person_lanes(members: { nil => [board.member] })

      assert_not lanes_of(board).key?(nil)
    end
  end

  def test_a_person_with_a_team_always_has_a_lane
    with_backlog_board do |board|
      alpha, = teams(board)
      anna = board.member
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      assert_equal [anna.id], lanes_of(board)['Alpha']
    end
  end

  def test_everyone_shows_all_members_without_a_team
    with_backlog_board do |board|
      bob = board.member
      carl = board.member
      board.task(iteration: 1, assignee: bob)
      stub_person_lanes(members: { nil => [bob, carl] })

      assert_equal [bob.id, carl.id], lanes_of(board, everyone: true)[nil]
    end
  end

  def test_a_card_is_in_the_lane_of_its_assignee_even_if_its_own_team_differs
    with_backlog_board do |board|
      alpha, = teams(board)
      anna = board.member
      task = board.task(iteration: 1, assignee: anna, team: 'Beta')
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      assert_equal [task.id], board.grid.lane_cards(alpha, anna, first_iteration(board)).map(&:id)
    end
  end

  def test_a_card_without_assignee_is_in_the_unassigned_lane_of_its_team
    with_backlog_board do |board|
      alpha, = teams(board)
      task = board.task(iteration: 1, team: 'Alpha')
      stub_person_lanes

      assert_equal [task.id], board.grid.lane_cards(alpha, nil, first_iteration(board)).map(&:id)
    end
  end

  def test_an_assignee_without_a_lane_gets_one_so_the_card_does_not_disappear
    with_backlog_board do |board|
      outsider = board.member
      task = board.task(iteration: 1, assignee: outsider)
      stub_person_lanes

      assert_equal [outsider.id], lanes_of(board)[nil]
      assert_equal [task.id], board.grid.lane_cards(nil, outsider, first_iteration(board)).map(&:id)
    end
  end

  def test_tasks_of_the_backlog_are_in_no_lane
    with_backlog_board do |board|
      anna = board.member
      board.task(assignee: anna)
      stub_person_lanes(members: { nil => [anna] })

      assert_empty board.grid.lane_cards(nil, anna, first_iteration(board))
    end
  end

  def test_cards_of_a_lane_are_in_rank_order
    with_backlog_board do |board|
      alpha, = teams(board)
      anna = board.member
      late = board.task(iteration: 1, assignee: anna, rank: 2000)
      early = board.task(iteration: 1, assignee: anna, rank: 1000)
      stub_person_lanes(members: { alpha => [anna] }, team_of: { anna => alpha })

      assert_equal [early.id, late.id], board.grid.lane_cards(alpha, anna, first_iteration(board)).map(&:id)
    end
  end

  def test_the_stamp_changes_when_the_members_change
    with_backlog_board do |board|
      alpha, = teams(board)
      stub_person_lanes
      before = board.grid.stamp

      stub_person_lanes(members: { alpha => [board.member] })

      assert_not_equal before, board.grid.stamp
    end
  end
end
