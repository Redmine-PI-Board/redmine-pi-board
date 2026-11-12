require_relative '../support/pi_board_backlog_board'

# PB-801: the findings of the plan check of a PI.
class PiBoardPlanCheckTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  def check(board, people: false)
    PiBoardPlanCheck.new(board.grid, people: people)
  end

  def kinds_of(check, issue)
    check.findings.select { |finding| finding.issue == issue }.map(&:kind)
  end

  def load(days, capacity)
    PiBoardLoads::Load.new(days: days, capacity: capacity, unestimated: 0)
  end

  def test_a_complete_task_has_no_finding
    with_backlog_board do |board|
      task = board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)

      assert_empty kinds_of(check(board), task)
    end
  end

  def test_a_task_without_estimate_assignee_feature_and_iteration
    with_backlog_board do |board|
      task = board.task

      assert_equal %i[no_estimate no_assignee no_feature no_iteration], kinds_of(check(board), task)
    end
  end

  def test_a_parent_that_is_no_pi_feature_does_not_count
    with_backlog_board do |board|
      task = board.task(parent: board.task, iteration: 1, assignee: board.member, estimate: 8)

      assert_equal [:no_feature], kinds_of(check(board), task)
    end
  end

  def test_done_tasks_are_not_checked
    with_backlog_board do |board|
      task = board.task(iteration: 1, closed: true)

      assert_empty kinds_of(check(board), task)
    end
  end

  def test_dependency_conflicts_are_findings_of_the_dependent_task
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      first = board.task(parent: feature, iteration: 2, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      finding = check(board).findings.find { |found| found.kind == :dependency }

      assert_equal second, finding.issue
      assert_equal first, finding.detail.predecessor
    end
  end

  def test_teams_over_capacity_by_the_view
    with_backlog_board do |board|
      alpha, = board.context.teams
      first = board.pi.iterations.first
      PiBoardLoads.any_instance.stubs(:of_team).returns(load(1, nil))
      PiBoardLoads.any_instance.stubs(:of_team).with(alpha, first).returns(load(12, 10))
      PiBoardLoads.any_instance.stubs(:of_team_lanes).returns(load(1, nil))

      team_findings = check(board).findings.select { |found| found.kind == :team_over }
      assert_equal [[alpha, first]], team_findings.map { |found| [found.team, found.iteration] }
      assert_empty check(board, people: true).findings.select { |found| found.kind == :team_over },
                   'in the people view the load of a team is that of its lanes'
    end
  end

  def test_people_over_capacity
    with_backlog_board do |board|
      anna = board.member
      second = board.pi.iterations.last
      PiBoardContext.any_instance.stubs(:people).returns([anna])
      PiBoardLoads.any_instance.stubs(:of_person).returns(load(1, nil))
      PiBoardLoads.any_instance.stubs(:of_person).with(anna, second).returns(load(5, 4))

      findings = check(board).findings.select { |found| found.kind == :person_over }

      assert_equal [[anna, second]], findings.map { |found| [found.person, found.iteration] }
      assert_equal 5, findings.first.detail.days
    end
  end

  def test_forecast_findings_and_absences_without_dates
    with_backlog_board do |board|
      task = board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)
      late = PiBoardForecast::LateEnd.new(task: task, end_date: Date.new(2026, 11, 20), limit: board.pi.iterations.first)
      absence = Issue.find(1)
      PiBoardForecast.any_instance.stubs(:findings).returns([late])
      PiBoardAbsences.any_instance.stubs(:undated).returns([absence])

      result = check(board)

      assert_equal [:forecast], kinds_of(result, task)
      assert_equal late, result.findings.find { |found| found.kind == :forecast }.detail
      assert_equal [:undated_absence], kinds_of(result, absence)
    end
  end

  def test_findings_are_grouped_by_check_in_a_fixed_order
    with_backlog_board do |board|
      board.task
      result = check(board)

      assert_equal %i[no_estimate no_assignee no_feature no_iteration], result.by_kind.map(&:first)
      assert_equal 4, result.count
    end
  end
end
