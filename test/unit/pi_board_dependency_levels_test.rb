# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The three levels of a dependency, the same for cards, lines and plan check.
class PiBoardDependencyLevelsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  # A forecast that knows only these findings and no dates.
  Forecast = Struct.new(:findings) do
    def of(_task) = nil
    def findings_of(task) = findings.select { |finding| finding.task == task }
  end

  def depend(predecessor, dependent)
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')
  end

  def level(board, predecessor, dependent, early: [])
    grid = board.grid
    levels = PiBoardDependencyLevels.new(grid.dependencies, Forecast.new(early))
    levels.of(grid.dependencies.all.find { |found| found.predecessor == predecessor && found.dependent == dependent })
  end

  def test_a_dependent_task_planned_before_its_predecessor_is_red
    with_backlog_board do |board|
      first = board.task(iteration: 2)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal :red, level(board, first, second)
    end
  end

  def test_a_forecast_start_before_the_predecessor_ends_is_red_also_in_order
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 2)
      depend(first, second)
      early = PiBoardForecast::EarlyStart.new(task: second, start_date: Date.new(2026, 11, 3), predecessor: first,
                                              predecessor_end: Date.new(2026, 11, 5))

      assert_equal :red, level(board, first, second, early: [early])
    end
  end

  def test_both_in_the_same_iteration_without_assignee_is_orange
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 1)
      depend(first, second)

      assert_equal :orange, level(board, first, second)
    end
  end

  # The level with the board's own forecast.
  def forecast_level(board, predecessor, dependent)
    grid = board.grid
    grid.dependency_levels.of(grid.dependencies.all.find { |found| found.predecessor == predecessor && found.dependent == dependent })
  end

  def test_one_person_in_order_within_the_iteration_is_blue
    with_backlog_board do |board|
      person = board.member
      first = board.task(iteration: 1, assignee: person, estimate: 8, rank: 1)
      second = board.task(iteration: 1, assignee: person, estimate: 8, rank: 2)
      depend(first, second)

      assert_equal :blue, forecast_level(board, first, second)
    end
  end

  def test_one_person_worked_in_the_wrong_order_is_red
    with_backlog_board do |board|
      person = board.member
      first = board.task(iteration: 1, assignee: person, estimate: 8, rank: 2)
      second = board.task(iteration: 1, assignee: person, estimate: 8, rank: 1)
      depend(first, second)

      assert_equal :red, forecast_level(board, first, second)
    end
  end

  # The forecast compares the days of all people, whatever their team.
  def test_a_task_of_another_team_forecast_to_start_before_its_predecessor_ends_is_red
    with_backlog_board do |board|
      anna = board.member
      ben = board.member
      first = board.task(iteration: 1, team: 'Alpha', assignee: anna, estimate: 8 * 3)
      second = board.task(iteration: 1, team: 'Beta', assignee: ben, estimate: 8)
      depend(first, second)

      assert_equal :red, forecast_level(board, first, second)
    end
  end

  def test_one_person_whose_tasks_do_not_fit_the_iteration_is_orange
    with_backlog_board do |board|
      person = board.member
      first = board.task(iteration: 1, assignee: person, estimate: 8 * 9, rank: 1)
      second = board.task(iteration: 1, assignee: person, estimate: 8 * 3, rank: 2)
      depend(first, second)

      assert_equal :orange, forecast_level(board, first, second)
    end
  end

  def test_one_person_without_estimates_is_orange
    with_backlog_board do |board|
      person = board.member
      first = board.task(iteration: 1, assignee: person)
      second = board.task(iteration: 1, assignee: person)
      depend(first, second)

      assert_equal :orange, forecast_level(board, first, second)
    end
  end

  def test_different_people_in_the_same_iteration_are_orange
    with_backlog_board do |board|
      anna = board.member
      ben = board.member
      first = board.task(iteration: 1, assignee: anna, estimate: 8)
      second = board.task(iteration: 1, assignee: ben, estimate: 8)
      depend(first, second)

      assert_equal :orange, forecast_level(board, first, second)
    end
  end

  def test_a_predecessor_in_an_earlier_iteration_is_blue
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task(iteration: 2)
      depend(first, second)

      assert_equal :blue, level(board, first, second)
    end
  end

  def test_an_end_without_an_iteration_has_no_level
    with_backlog_board do |board|
      first = board.task(iteration: 1)
      second = board.task
      depend(first, second)

      assert_nil level(board, first, second)
    end
  end

  def test_flagged_lists_red_before_orange_and_leaves_blue_out
    with_backlog_board do |board|
      a = board.task(iteration: 1)
      b = board.task(iteration: 1)
      c = board.task(iteration: 2)
      d = board.task(iteration: 2)
      depend(a, b)          # orange
      depend(c, a)          # red
      depend(b, d)          # blue
      levels = PiBoardDependencyLevels.new(board.grid.dependencies, Forecast.new([]))

      assert_equal [[c.id, a.id, :red], [a.id, b.id, :orange]],
                   levels.flagged.map { |dependency, found| [dependency.predecessor.id, dependency.dependent.id, found] }
      assert_equal [:red], levels.flagged_of(c).map(&:last)
    end
  end
end
