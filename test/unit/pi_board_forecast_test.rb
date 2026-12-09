# frozen_string_literal: true

require_relative '../test_helper'

# Forecast dates of the work in a person's lane.
class PiBoardForecastTest < ActiveSupport::TestCase
  # John Smith (2) and Dave Lopper (3) are members of project 1. 2026-PI4-I1
  # runs from Monday 5 to Sunday 18 October 2026 (ten working days), 2026-PI4-I2
  # from Monday 19 October to Sunday 1 November.
  def setup
    @project = Project.find(1)
    @remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true,
                                          trackers: Tracker.all)
    @overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true,
                                        trackers: Tracker.all)
    @rank = IssueCustomField.create!(name: 'Rank', field_format: 'float', is_for_all: true, trackers: Tracker.all)
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @values = { 'tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' },
                'pi_start_dates' => { '2026-PI4' => '2026-10-05' },
                'remaining_estimate_field_id' => @remaining.id.to_s, 'overlap_field_id' => @overlap.id.to_s,
                'rank_field_id' => @rank.id.to_s }
    @tasks = []
    User.current = User.find(1)
  end

  def task(days, user_id: 2, version: @i1, remaining: nil, overlap: nil, rank: nil, **attrs)
    @tasks << Issue.generate!(project: @project, tracker_id: 1, fixed_version: version, assigned_to_id: user_id,
                              estimated_hours: days && days * 8,
                              custom_field_values: { @remaining.id => remaining && remaining * 8,
                                                     @overlap.id => overlap, @rank.id => rank },
                              **attrs)
    @tasks.last
  end

  def forecast
    context = PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(@values))
    PiBoardForecast.new(context, @tasks, PiBoardCapacities.new(context, context.pi('2026-PI4')),
                        PiBoardDependencies.new(context, @tasks))
  end

  # The forecast of a task as days of October 2026, e.g. [5, 6].
  def days(task, forecast = self.forecast)
    result = forecast.of(task)
    result && [result.start_date, result.end_date].map { |date| date.month == 10 ? date.day : date }
  end

  def absence(user_id, from, to)
    Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: user_id, start_date: from, due_date: to)
  end

  def test_tasks_are_scheduled_one_after_another_from_the_start_of_the_iteration
    a = task(2)
    b = task(1)
    c = task(0.5)
    d = task(0.5)
    f = forecast

    assert_equal [5, 6], days(a, f)
    assert_equal [7, 7], days(b, f)
    assert_equal [8, 8], days(c, f)
    assert_equal [8, 8], days(d, f), 'the rest of the same day'
  end

  def test_each_person_and_iteration_is_a_lane_of_its_own
    task(3)
    other_person = task(1, user_id: 3)
    other_iteration = task(1, version: @i2)
    f = forecast

    assert_equal [5, 5], days(other_person, f)
    assert_equal [19, 19], days(other_iteration, f)
  end

  def test_non_working_days_and_absences_are_skipped
    absence(2, '2026-10-06', '2026-10-07')
    a = task(2)
    b = task(4)
    f = forecast

    assert_equal [5, 8], days(a, f), 'Monday and, after the absence, Thursday'
    assert_equal [9, 14], days(b, f), 'Friday, then Monday to Wednesday'
  end

  # A public holiday is skipped like a weekend, and the capacity is spread over the days left, as it
  # is net of holidays already.
  def test_public_holidays_are_skipped_when_switched_on
    a = task(2)
    @values['holidays_enabled'] = '1'
    @values['holidays'] = "2026-10-06 Town fair\n10-07 Founding Day"
    assert_equal [5, 8], days(a), 'Monday, then over the two holidays to Thursday'

    @values['holidays_enabled'] = '0'
    assert_equal [5, 6], days(a), 'off: the holidays count as working days'
  end

  def test_a_capacity_is_spread_over_the_working_days_without_holidays
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)    # ten working days less two holidays
    @values['holidays_enabled'] = '1'
    @values['holidays'] = "2026-10-06 Town fair\n2026-10-07 Founding Day"
    a = task(2)

    assert_equal [5, 8], days(a), 'one day of work per working day, skipping the holidays'
  end

  def test_capacity_sets_the_work_done_per_working_day
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 5)    # half a day of work per working day
    absence(2, '2026-10-06', '2026-10-06')                        # skipped, not taken off twice
    a = task(1)
    b = task(0.5)
    f = forecast

    assert_equal [5, 7], days(a, f)
    assert_equal [8, 8], days(b, f)
  end

  def test_unfinished_tasks_take_their_remaining_estimate
    closed = IssueStatus.where(is_closed: true).first
    a = task(3, remaining: 1)
    b = task(3, remaining: 1, status: closed)
    c = task(1)
    f = forecast

    assert_equal [5, 5], days(a, f)
    assert_equal [6, 8], days(b, f), 'closed: the estimate'
    assert_equal [9, 9], days(c, f)
  end

  def test_tasks_are_worked_on_in_rank_order_then_by_priority_and_number
    low = task(1)
    urgent = task(1, priority: IssuePriority.find(7))
    second = task(1, rank: 2)
    first = task(1, rank: 1.5)
    f = forecast

    assert_equal [[5, 5], [6, 6], [7, 7], [8, 8]], [first, second, urgent, low].map { |t| days(t, f) }
  end

  def test_no_forecast_without_estimate_assignee_or_dates
    no_estimate = task(nil)
    unassigned = task(1, user_id: nil)
    after = task(1)
    Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')   # no start date
    undated = task(1, version: Version.last)
    f = forecast

    assert_nil f.of(no_estimate)
    assert_nil f.of(unassigned)
    assert_nil f.of(undated)
    assert_equal [5, 5], days(after, f), 'a task without an estimate takes no time'
  end

  def test_no_forecast_for_a_person_without_any_capacity
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 0)
    assert_nil forecast.of(task(1))
  end

  def test_task_forecast_to_end_after_its_iteration_is_a_finding
    fits = task(10)
    late = task(1)
    f = forecast

    assert_equal [5, 16], days(fits, f)
    assert_empty f.findings_of(fits)
    finding = f.findings_of(late).first
    assert_kind_of PiBoardForecast::LateEnd, finding
    assert_equal [Date.new(2026, 10, 19), '2026-PI4-I1'], [finding.end_date, finding.limit.name]
    assert_equal [finding], f.findings
  end

  def test_task_that_may_overlap_may_end_in_the_next_iteration
    task(9)
    overlapping = task(3, overlap: '1')
    assert_equal [16, 20], days(overlapping)
    assert_empty forecast.findings

    too_long = task(10, overlap: '1')
    finding = forecast.findings_of(too_long).first
    assert_equal '2026-PI4-I2', finding.limit.name
    assert_equal Date.new(2026, 11, 3), finding.end_date
  end

  def test_an_overlapping_task_whose_next_iteration_has_no_due_date_is_no_finding
    @i2.update!(effective_date: nil)
    overlapping = task(12, overlap: '1')

    assert_equal [5, 20], days(overlapping)
    assert_empty forecast.findings
  end

  def test_task_forecast_to_start_before_its_predecessor_ends_is_a_finding_across_people
    predecessor = task(3)                         # John Smith: 5 to 7 October
    dependent = task(1, user_id: 3)               # Dave Lopper: 5 October
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    finding = forecast.findings_of(dependent).first
    assert_kind_of PiBoardForecast::EarlyStart, finding
    assert_equal [Date.new(2026, 10, 5), predecessor, Date.new(2026, 10, 7)],
                 [finding.start_date, finding.predecessor, finding.predecessor_end]
    assert_empty forecast.findings_of(predecessor)
  end

  def test_task_forecast_to_start_once_its_predecessor_is_done_is_no_finding
    predecessor = task(3)                         # John Smith: 5 to 7 October
    task(2, user_id: 3, rank: 1)                  # Dave Lopper is busy on 5 and 6 October
    dependent = task(1, user_id: 3, rank: 2)      # and starts this on 7 October
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    assert_equal [7, 7], days(dependent)
    assert_empty forecast.findings
  end

  def test_dependency_on_an_overlapping_task_is_checked_against_its_forecast_end
    task(9)
    predecessor = task(3, overlap: '1')           # ends on 20 October, in the next iteration
    dependent = task(1, user_id: 3, version: @i2) # a later iteration, but starts on 19 October
    IssueRelation.create!(issue_from: predecessor, issue_to: dependent, relation_type: 'precedes')

    dependencies = PiBoardDependencies.new(PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(@values)),
                                           @tasks)
    assert_equal [:fine], dependencies.all.map { |dependency| dependencies.order_of(dependency) }, 'fine by iteration'
    assert_equal [PiBoardForecast::EarlyStart], forecast.findings.map(&:class)
  end

  def test_forecast_never_changes_the_dates_of_an_issue
    issue = task(2)
    before = [issue.start_date, issue.due_date, issue.updated_on]
    forecast.findings

    assert_equal before, issue.reload.then { |i| [i.start_date, i.due_date, i.updated_on] }
  end
end
