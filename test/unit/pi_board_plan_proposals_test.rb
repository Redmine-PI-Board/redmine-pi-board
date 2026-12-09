# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# A proposed plan for the unplanned tasks of a PI.
class PiBoardPlanProposalsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  # The test PI's iterations end in November and December 2026: proposals never go to an ended one.
  setup { travel_to Date.new(2026, 11, 2) }

  def depend(predecessor, dependent)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
  end

  def capacity(person, iteration, days)
    PiBoardCapacity.create!(user: person, version: iteration, days: days)
  end

  def proposals(board)
    PiBoardPlanProposals.new(board.grid).proposals
  end

  # [task id, number of the iteration or nil] of each proposal, in order.
  def plan(board)
    proposals(board).map { |proposal| [proposal.task.id, proposal.to && proposal.to.number] }
  end

  # Board settings with "Team of a person" (a user field with the team names).
  def with_person_teams(board)
    field = UserCustomField.create!(name: 'Person team', field_format: 'list', possible_values: %w[Alpha Beta])
    with_settings(plugin_redmine_pi_board: board.settings.merge('person_team_field_id' => field.id.to_s)) { yield field }
  end

  def in_team(person, field, team)
    person.custom_field_values = { field.id => team }
    person.save!
    person
  end

  def test_tasks_follow_the_rank_of_their_feature_and_fill_the_iterations
    with_backlog_board do |board|
      anna = board.member
      [1, 2].each { |number| capacity(anna, board.version(number), 1) }
      second = board.feature(rank: 2)
      first = board.feature(rank: 1)
      late = board.task(parent: second, assignee: anna, estimate: 8)
      early = board.task(parent: first, assignee: anna, estimate: 8)

      assert_equal [[early.id, 1], [late.id, 2]], plan(board)
    end
  end

  def test_tasks_of_a_feature_follow_their_own_rank
    with_backlog_board do |board|
      anna = board.member
      capacity(anna, board.version(1), 1)
      feature = board.feature
      b = board.task(parent: feature, assignee: anna, estimate: 8, rank: 2)
      a = board.task(parent: feature, assignee: anna, estimate: 8, rank: 1)

      assert_equal [[a.id, 1], [b.id, 2]], plan(board)
    end
  end

  def test_capacity_is_filled_and_the_rest_spills_to_the_next_iteration
    with_backlog_board do |board|
      anna = board.member
      capacity(anna, board.version(1), 3)
      board.task(iteration: 1, assignee: anna, estimate: 8)
      feature = board.feature
      tasks = Array.new(3) { |i| board.task(parent: feature, assignee: anna, estimate: 8, rank: i) }

      assert_equal [[tasks[0].id, 1], [tasks[1].id, 1], [tasks[2].id, 2]], plan(board)
    end
  end

  def test_a_task_comes_after_its_predecessors_also_proposed_ones
    with_backlog_board do |board|
      first = board.feature(rank: 1)
      second = board.feature(rank: 2)
      dependent = board.task(parent: first)
      predecessor = board.task(parent: second)
      depend(predecessor, dependent)

      assert_equal [[predecessor.id, 1], [dependent.id, 2]], plan(board)
    end
  end

  def test_a_planned_predecessor_counts_and_no_estimate_is_no_load
    with_backlog_board do |board|
      anna = board.member
      capacity(anna, board.version(2), 0)
      predecessor = board.task(iteration: 1)
      dependent = board.task(parent: board.feature, assignee: anna)
      depend(predecessor, dependent)

      proposal = proposals(board).sole
      assert_equal board.version(2).id, proposal.to.id
      assert_equal [predecessor], proposal.waits_for.map(&:first)
    end
  end

  def test_a_locked_iteration_is_skipped
    with_backlog_board do |board|
      board.version(1).update!(status: 'locked')
      task = board.task(parent: board.feature, estimate: 8)

      assert_equal [[task.id, 2]], plan(board)
    end
  end

  def test_no_room_in_any_iteration
    with_backlog_board do |board|
      anna = board.member
      [1, 2].each { |number| capacity(anna, board.version(number), 0.5) }
      task = board.task(parent: board.feature, assignee: anna, estimate: 8)

      proposal = proposals(board).sole
      assert_equal [task, nil, :no_room], [proposal.task, proposal.to, proposal.problem]
    end
  end

  def test_a_predecessor_that_is_not_planned_keeps_the_task_out
    with_backlog_board do |board|
      loose = board.task
      task = board.task(parent: board.feature)
      depend(loose, task)

      proposal = proposals(board).sole
      assert_equal [nil, :predecessor_unplaced, [loose]], [proposal.to, proposal.problem, proposal.waits_for.map(&:first)]
    end
  end

  def test_planned_tasks_closed_tasks_and_tasks_of_other_features_are_left_out
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, iteration: 1)
      board.task(parent: feature, closed: true)
      board.task(parent: board.feature(pi: PiBoardBacklogBoard::OTHER_PI))
      board.task

      assert_empty proposals(board)
    end
  end

  def test_an_unassigned_task_gets_the_person_of_its_team_with_the_most_room
    with_backlog_board do |board|
      with_person_teams(board) do |field|
        anna = in_team(board.member, field, 'Alpha')
        ben = in_team(board.member, field, 'Alpha')
        in_team(board.member, field, 'Beta')
        [anna, ben].each { |person| capacity(person, board.version(1), 3) }
        board.task(iteration: 1, assignee: anna, estimate: 16)
        board.task(parent: board.feature, team: 'Alpha', estimate: 8)

        proposal = proposals(board).sole
        assert_equal [ben, true, board.version(1).id], [proposal.assignee, proposal.assign, proposal.to.id]
      end
    end
  end

  def test_the_person_with_room_earliest_wins
    with_backlog_board do |board|
      with_person_teams(board) do |field|
        anna = in_team(board.member, field, 'Alpha')
        ben = in_team(board.member, field, 'Alpha')
        capacity(anna, board.version(1), 0)
        capacity(ben, board.version(1), 1)
        board.task(parent: board.feature, team: 'Alpha', estimate: 8)

        assert_equal ben, proposals(board).sole.assignee
      end
    end
  end

  def test_without_a_team_the_task_stays_unassigned
    with_backlog_board do |board|
      with_person_teams(board) do |field|
        in_team(board.member, field, 'Alpha')
        task = board.task(parent: board.feature, estimate: 8)

        proposal = proposals(board).sole
        assert_equal [task, nil, false, board.version(1).id], [proposal.task, proposal.assignee, proposal.assign, proposal.to.id]
      end
    end
  end
end
