# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'

# The findings of the plan check of a PI.
class PiBoardPlanCheckTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  # Every finding: those of the cards, and the others.
  def findings(board, people: false)
    grid = board.grid
    check = PiBoardPlanCheck.new(grid, people: people)
    grid.placed_cards.flat_map { |task, _, iteration| check.of_task(task, iteration) } + check.of_plan
  end

  def kinds_of(findings, issue)
    findings.select { |finding| finding.issue == issue }.map(&:kind)
  end

  def load(days, capacity)
    PiBoardLoads::Load.new(days: days, capacity: capacity, unestimated: 0)
  end

  def test_a_complete_task_has_no_finding
    with_backlog_board do |board|
      task = board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)

      assert_empty kinds_of(findings(board), task)
    end
  end

  def test_a_task_without_estimate_assignee_feature_and_iteration
    with_backlog_board do |board|
      task = board.task

      assert_equal [:no_estimate, :no_assignee, :no_feature, :no_iteration], kinds_of(findings(board), task)
    end
  end

  def test_a_parent_that_is_no_pi_feature_does_not_count
    with_backlog_board do |board|
      task = board.task(parent: board.task, iteration: 1, assignee: board.member, estimate: 8)

      assert_equal [:no_feature], kinds_of(findings(board), task)
    end
  end

  def test_done_tasks_are_not_checked
    with_backlog_board do |board|
      task = board.task(iteration: 1, closed: true)

      assert_empty kinds_of(findings(board), task)
    end
  end

  def test_dependency_conflicts_are_findings_of_the_dependent_task
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      first = board.task(parent: feature, iteration: 2, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      finding = findings(board).find { |found| found.kind == :dependency_red }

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

      team_findings = findings(board).select { |found| found.kind == :team_over }
      assert_equal [[alpha, first]], team_findings.map { |found| [found.team, found.iteration] }
      assert_empty findings(board, people: true).select { |found| found.kind == :team_over },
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

      over = findings(board).select { |found| found.kind == :person_over }

      assert_equal [[anna, second]], over.map { |found| [found.person, found.iteration] }
      assert_equal 5, over.first.detail.days
    end
  end

  # As soon as anybody has a capacity in the PI.
  def test_people_with_work_but_no_capacity
    with_backlog_board do |board|
      anna = board.member
      ben = board.member
      board.task(iteration: 1, assignee: anna, estimate: 8)
      listed = -> { findings(board).select { |found| found.kind == :no_capacity }.map { |found| [found.person, found.iteration.name] } }
      assert_empty listed.call

      PiBoardCapacity.create!(user: ben, version: board.version(1), days: 5)
      assert_equal [[anna, board.version(1).name]], listed.call
    end
  end

  def test_forecast_findings_and_absences_without_dates
    with_backlog_board do |board|
      task = board.task(parent: board.feature, iteration: 1, assignee: board.member, estimate: 8)
      late = PiBoardForecast::LateEnd.new(task: task, end_date: Date.new(2026, 11, 20), limit: board.pi.iterations.first)
      absence = Issue.find(1)
      PiBoardForecast.any_instance.stubs(:findings).returns([late])
      PiBoardAbsences.any_instance.stubs(:undated).returns([absence])

      result = findings(board)

      assert_equal [:forecast], kinds_of(result, task)
      assert_equal late, result.find { |found| found.kind == :forecast }.detail
      assert_equal [:undated_absence], kinds_of(result, absence)
    end
  end

  # A PI-Feature of the PI without any task is a finding, so no feature is forgotten.
  def test_a_feature_of_the_pi_without_tasks_is_a_finding
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')

      assert_equal [:no_tasks], kinds_of(findings(board), feature)
    end
  end

  def test_the_finding_disappears_with_the_first_task
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)

      assert_empty kinds_of(findings(board), feature)
    end
  end

  def test_a_done_task_also_counts_as_a_breakdown
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, closed: true)

      assert_empty kinds_of(findings(board), feature)
    end
  end

  def test_features_of_other_pis_and_closed_features_are_not_checked
    with_backlog_board do |board|
      other = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      closed = board.feature
      closed.update_column(:status_id, IssueStatus.where(is_closed: true).first.id)

      assert_empty kinds_of(findings(board), other)
      assert_empty kinds_of(findings(board), closed)
    end
  end

  # The plan check lists the red and the orange dependencies, red first.
  def test_a_dependency_within_one_iteration_is_an_orange_finding
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      ben = board.member
      first = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: ben, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      assert_includes kinds_of(findings(board), second), :dependency_orange
      assert_not_includes kinds_of(findings(board), second), :dependency_red
    end
  end

  def test_one_person_in_order_within_one_iteration_is_no_finding
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      first = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      assert_empty kinds_of(findings(board), second) & [:dependency_orange, :dependency_red]
    end
  end

  def test_an_early_start_is_a_red_dependency_and_not_listed_twice
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      first = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 2, assignee: anna, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')
      early = PiBoardForecast::EarlyStart.new(task: second, start_date: Date.new(2026, 11, 3), predecessor: first,
                                              predecessor_end: Date.new(2026, 11, 5))
      PiBoardForecast.any_instance.stubs(:findings).returns([early])

      result = findings(board)

      assert_equal [:dependency_red], kinds_of(result, second)
      assert_equal early, result.find { |found| found.kind == :dependency_red }.detail
    end
  end
end
