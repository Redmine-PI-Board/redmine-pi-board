# frozen_string_literal: true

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

      assert_equal [:no_estimate, :no_assignee, :no_feature, :no_iteration], kinds_of(check(board), task)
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

      finding = check(board).findings.find { |found| found.kind == :dependency_red }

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

      assert_equal [:no_estimate, :no_assignee, :no_feature, :no_iteration], result.by_kind.map(&:first)
      assert_equal 4, result.count
    end
  end

  # PB-803: a PI-Feature of the PI without any task is a finding, so no feature is forgotten.
  def test_a_feature_of_the_pi_without_tasks_is_a_finding
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')

      assert_equal [:no_tasks], kinds_of(check(board), feature)
      assert_equal :no_tasks, check(board).by_kind.first.first
    end
  end

  def test_the_finding_disappears_with_the_first_task
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature)

      assert_empty kinds_of(check(board), feature)
    end
  end

  def test_a_done_task_also_counts_as_a_breakdown
    with_backlog_board do |board|
      feature = board.feature
      board.task(parent: feature, closed: true)

      assert_empty kinds_of(check(board), feature)
    end
  end

  def test_features_of_other_pis_and_closed_features_are_not_checked
    with_backlog_board do |board|
      other = board.feature(pi: PiBoardBacklogBoard::OTHER_PI)
      closed = board.feature
      closed.update_column(:status_id, IssueStatus.where(is_closed: true).first.id)

      assert_empty kinds_of(check(board), other)
      assert_empty kinds_of(check(board), closed)
    end
  end

  # PB-608: the plan check lists the red and the orange dependencies, red first.
  def test_a_dependency_within_one_iteration_is_an_orange_finding
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      ben = board.member
      first = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: ben, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      assert_includes kinds_of(check(board), second), :dependency_orange
      assert_not_includes kinds_of(check(board), second), :dependency_red
    end
  end

  def test_one_person_in_order_within_one_iteration_is_no_finding
    with_backlog_board do |board|
      feature = board.feature
      anna = board.member
      first = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      second = board.task(parent: feature, iteration: 1, assignee: anna, estimate: 8)
      IssueRelation.create!(issue_from: first, issue_to: second, relation_type: 'precedes')

      assert_empty kinds_of(check(board), second) & [:dependency_orange, :dependency_red]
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

      result = check(board)

      assert_equal [:dependency_red], kinds_of(result, second)
      assert_equal early, result.findings.find { |found| found.kind == :dependency_red }.detail
    end
  end

  # PB-908: the board's PI-Features are not loaded a second time for the check.
  def test_the_check_reuses_the_features_it_is_given
    with_backlog_board do |board|
      board.feature(subject: 'Gipfeli app')
      features = PiBoardFeatures.new(board.context, board.pi, board.scope, board.grid)
      features.entries
      PiBoardFeatures.expects(:new).never

      result = PiBoardPlanCheck.new(features.grid, features: features)

      assert_equal [:no_tasks], result.findings.map(&:kind).uniq & [:no_tasks]
    end
  end
end
