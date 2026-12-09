# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# Proposals that fix the red dependencies of a PI.
class PiBoardFixProposalsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  # The test PI's iterations end in November and December 2026: proposals never go to an ended one.
  setup { travel_to Date.new(2026, 11, 2) }

  def depend(predecessor, dependent)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
  end

  # Iterations 3 and 4 of the PI, two weeks each after iteration 2.
  def more_iterations(board, locked: nil)
    { 3 => Date.new(2026, 12, 11), 4 => Date.new(2026, 12, 25) }.to_h do |number, due|
      [number, Version.create!(project: board.project, name: "#{PiBoardBacklogBoard::PI}-I#{number}",
                               status: number == locked ? 'locked' : 'open', effective_date: due)]
    end
  end

  def proposals(board)
    PiBoardFixProposals.new(board.grid).proposals
  end

  def moves(board)
    proposals(board).map { |proposal| [proposal.task.id, proposal.from.name[-2..], proposal.to&.name&.[](-2..)] }
  end

  def test_a_task_planned_before_its_predecessor_goes_to_the_iteration_after_it
    with_backlog_board do |board|
      more_iterations(board)
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      proposal = proposals(board).sole
      assert_equal [second.id, 'I1', 'I3'], [proposal.task.id, proposal.from.name[-2..], proposal.to.name[-2..]]
      assert_equal [[first, board.pi.iterations[1]]], proposal.waits_for.map { |issue, iteration, _| [issue, iteration] }
      assert_nil proposal.problem
      assert_not proposal.assign
    end
  end

  def test_dependencies_in_order_need_no_fix
    with_backlog_board do |board|
      depend(board.task(iteration: 1), board.task(iteration: 2))

      assert_empty proposals(board)
    end
  end

  def test_a_chain_is_fixed_in_one_go
    with_backlog_board do |board|
      more_iterations(board)
      a = board.task(iteration: 2)
      c = board.task(iteration: 2)
      b = board.task(iteration: 1)
      depend(b, c)
      depend(a, b)

      assert_equal [[b.id, 'I1', 'I3'], [c.id, 'I2', 'I4']], moves(board)
    end
  end

  def test_a_full_iteration_is_skipped
    with_backlog_board do |board|
      iterations = more_iterations(board)
      anna = board.member
      PiBoardCapacity.create!(user: anna, version: iterations[3], days: 2)
      board.task(iteration: 2, assignee: anna, estimate: 8).update!(fixed_version: iterations[3])
      first = board.task(iteration: 2)
      second = board.task(iteration: 1, assignee: anna, estimate: 16)
      depend(first, second)

      assert_equal [[second.id, 'I1', 'I4']], moves(board)
    end
  end

  def test_room_left_is_used
    with_backlog_board do |board|
      iterations = more_iterations(board)
      anna = board.member
      PiBoardCapacity.create!(user: anna, version: iterations[3], days: 3)
      board.task(iteration: 2, assignee: anna, estimate: 8).update!(fixed_version: iterations[3])
      first = board.task(iteration: 2)
      second = board.task(iteration: 1, assignee: anna, estimate: 16)
      depend(first, second)

      assert_equal [[second.id, 'I1', 'I3']], moves(board)
    end
  end

  def test_a_locked_iteration_is_skipped
    with_backlog_board do |board|
      more_iterations(board, locked: 3)
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal [[second.id, 'I1', 'I4']], moves(board)
    end
  end

  def test_a_closed_iteration_is_skipped
    with_backlog_board do |board|
      more_iterations(board)[3].update!(status: 'closed')
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal [[second.id, 'I1', 'I4']], moves(board)
    end
  end

  # Where the forecast knows when the predecessor is done, the task goes to an iteration that starts later.
  def test_an_iteration_that_starts_before_the_predecessor_is_forecast_to_be_done_is_skipped
    with_backlog_board do |board|
      more_iterations(board) # I3 starts on 28 November, I4 on 12 December
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)
      PiBoardForecast.any_instance.stubs(:of).returns(nil)
      PiBoardForecast.any_instance.stubs(:of).with(first).returns(stub(end_date: Date.new(2026, 12, 4)))

      proposal = proposals(board).sole
      assert_equal 'I4', proposal.to.name[-2..]
      assert_equal [[first, Date.new(2026, 12, 4)]], proposal.waits_for.map { |issue, _, done| [issue, done] }
    end
  end

  # The capacity taken by the moves proposed before counts as the cards already there do.
  def test_the_moves_proposed_before_take_their_room
    with_backlog_board do |board|
      iterations = more_iterations(board)
      anna = board.member
      PiBoardCapacity.create!(user: anna, version: iterations[3], days: 2)
      first = board.task(iteration: 2)
      early = board.task(iteration: 1, assignee: anna, estimate: 16)
      late = board.task(iteration: 1, assignee: anna, estimate: 8)
      [early, late].each { |task| depend(first, task) }

      assert_equal [[early.id, 'I1', 'I3'], [late.id, 'I1', 'I4']], moves(board)
    end
  end

  def test_nothing_fits_when_the_predecessor_is_in_the_last_iteration
    with_backlog_board do |board|
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      proposal = proposals(board).sole
      assert_nil proposal.to
      assert_equal :no_room, proposal.problem
    end
  end

  def test_a_closed_task_is_not_moved
    with_backlog_board do |board|
      more_iterations(board)
      depend(board.task(iteration: 2), board.task(iteration: 1, closed: true))

      assert_empty proposals(board)
    end
  end

  def test_an_iteration_that_has_ended_is_never_proposed
    with_backlog_board do |board|
      more_iterations(board)
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal [[second.id, 'I1', 'I3']], moves(board)
      travel_to Date.new(2026, 12, 12) do # iteration 3 ended on 11.12.
        assert_equal [[second.id, 'I1', 'I4']], moves(board)
      end
    end
  end
end
