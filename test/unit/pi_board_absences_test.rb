# frozen_string_literal: true

require_relative '../test_helper'

# Absences of the people on the board and what they do to capacity.
class PiBoardAbsencesTest < ActiveSupport::TestCase
  # Tracker 3 is the absence tracker. Dave Lopper (3) and John Smith (2) are
  # members of project 1. The iteration 2026-PI4-I1 runs from Monday 5 to
  # Sunday 18 October 2026: ten working days.
  def setup
    @project = Project.find(1)
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')
    @values = { 'tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' },
                'pi_start_dates' => { '2026-PI4' => '2026-10-05' } }
    User.current = User.find(1)
  end

  def context
    PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(@values))
  end

  def absence(user_id, from, to, project: @project, **attrs)
    Issue.generate!(project: project, tracker_id: 3, assigned_to_id: user_id, start_date: from, due_date: to,
                    subject: 'Away', **attrs)
  end

  def iteration(ctx, name = '2026-PI4')
    ctx.pi(name).iterations.first
  end

  def test_absences_of_a_person_are_dated_issues_of_the_absence_tracker_in_any_project
    later = absence(2, '2026-10-14', '2026-10-16')
    first = absence(2, '2026-10-08', '2026-10-12', project: Project.find(2))   # not a project of the board
    absence(3, '2026-10-08', '2026-10-08')
    Issue.generate!(project: @project, tracker_id: 1, assigned_to_id: 2, start_date: '2026-10-05', due_date: '2026-10-06')

    absences = context.absences.of(User.find(2))

    assert_equal [first, later], absences.map(&:issue)
    assert_equal [Date.new(2026, 10, 8), Date.new(2026, 10, 12)], [absences.first.start_date, absences.first.end_date]
    assert_equal first.id, absences.first.id
  end

  def test_no_absences_without_an_absence_tracker
    absence(2, '2026-10-08', '2026-10-12')
    @values['tracker_roles'].delete('3')

    assert_empty context.absences.of(User.find(2))
    assert_empty context.absences.undated
  end

  def test_absences_without_both_dates_are_undated_and_count_nowhere
    no_due = absence(2, '2026-10-08', nil)
    no_dates = absence(3, nil, nil)
    ctx = context

    assert_empty ctx.absences.of(User.find(2))
    assert_equal [no_dates, no_due].sort_by(&:id), ctx.absences.undated.sort_by(&:id)
    assert_equal 1.0, ctx.absences.presence(User.find(2), iteration(ctx).dates)
  end

  def test_only_absences_the_user_may_see
    absence(2, '2026-10-08', '2026-10-12', project: Project.find(2))   # private project, user 3 is no member
    absence(2, '2026-10-14', '2026-10-14', is_private: true)

    with_current_user User.find(3) do
      assert_empty context.absences.of(User.find(2))
    end
    with_current_user User.find(2) do
      assert_equal 2, context.absences.of(User.find(2)).size
    end
  end

  def test_working_days_skip_absences_and_non_working_week_days
    absence(2, '2026-10-08', '2026-10-12')     # Thursday to Monday
    absence(2, '2026-10-12', '2026-10-13')     # overlapping absences count once
    ctx = context

    days = ctx.absences.working_days(User.find(2), iteration(ctx).dates)

    assert_equal [5, 6, 7, 14, 15, 16], days.map(&:day)
    assert_equal 10, ctx.absences.working_days(User.find(3), iteration(ctx).dates).size
    assert_in_delta 0.6, ctx.absences.presence(User.find(2), iteration(ctx).dates)
    assert_equal 1.0, ctx.absences.presence(User.find(3), iteration(ctx).dates)
  end

  def test_redmines_non_working_days_are_never_absent_days
    absence(2, '2026-10-10', '2026-10-11')     # a weekend
    ctx = context
    assert_equal 1.0, ctx.absences.presence(User.find(2), iteration(ctx).dates)

    with_settings non_working_week_days: %w[5 6 7] do
      ctx = context
      assert_equal 8, ctx.absences.working_days(User.find(2), iteration(ctx).dates).size
    end
  end

  def test_absences_reduce_the_capacity_in_proportion_to_the_working_days_they_remove
    absence(2, '2026-10-08', '2026-10-12')     # 3 of 10 working days
    absence(2, '2026-12-28', '2027-01-08')     # in an iteration without a start date
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    PiBoardCapacity.create!(user_id: 3, version: @i1, days: 5)
    PiBoardCapacity.create!(user_id: 2, version: @i2, days: 8)
    ctx = context
    capacities = PiBoardCapacities.new(ctx, ctx.pi('2026-PI4'))

    assert_equal 8.0, capacities.of(User.find(2), iteration(ctx)), 'as entered'
    assert_in_delta 5.6, capacities.available(User.find(2), iteration(ctx))
    assert_equal 5.0, capacities.available(User.find(3), iteration(ctx))
    assert_in_delta 10.6, capacities.of_team(nil, iteration(ctx)), 0.001, 'a team has what its people have left'

    capacities = PiBoardCapacities.new(ctx, ctx.pi('2026-PI5'))
    assert_equal 8.0, capacities.available(User.find(2), iteration(ctx, '2026-PI5')), 'no dates, nothing taken off'
    assert_nil capacities.available(User.find(3), iteration(ctx, '2026-PI5')), 'not set'
  end

  # The capacity is net of public holidays already: a holiday is no working day, so it is neither an
  # absent day nor taken off a capacity.
  def test_a_public_holiday_is_never_an_absent_day_and_takes_nothing_off_the_capacity
    @values['holidays_enabled'] = '1'
    @values['holidays'] = '2026-10-07 Founding Day'
    absence(2, '2026-10-06', '2026-10-08')     # Tuesday to Thursday, over the holiday
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 9)
    PiBoardCapacity.create!(user_id: 3, version: @i1, days: 5)
    ctx = context
    capacities = PiBoardCapacities.new(ctx, ctx.pi('2026-PI4'))

    assert_in_delta 7.0, capacities.available(User.find(2), iteration(ctx)), 0.001, '2 of 9 working days away'
    assert_equal 5.0, capacities.available(User.find(3), iteration(ctx))
  end

  def test_person_load_is_against_the_capacity_after_absences
    absence(2, '2026-10-08', '2026-10-12')
    PiBoardCapacity.create!(user_id: 2, version: @i1, days: 8)
    ctx = context
    loads = PiBoardLoads.new(ctx, [], PiBoardCapacities.new(ctx, ctx.pi('2026-PI4')))

    assert_in_delta 5.6, loads.of_person(User.find(2), iteration(ctx)).capacity
  end

  def test_stamp_changes_with_the_absences
    before = context.absences.stamp
    issue = absence(2, '2026-10-08', '2026-10-12')
    added = context.absences.stamp
    assert_not_equal before, added

    issue.update_columns(due_date: '2026-10-13', updated_on: 1.minute.from_now)
    assert_not_equal added, context.absences.stamp
  end

  # The forecast asks for the same ranges for every person; they are
  # worked out once and shared, so nobody may change them.
  def test_the_week_days_of_a_range_are_worked_out_once
    absences = context.absences
    dates = Date.new(2026, 10, 5)..Date.new(2026, 10, 18)

    assert_same absences.week_days(dates), absences.week_days(dates.first..dates.last)
    assert absences.week_days(dates).frozen?
    assert_equal 10, absences.working_days(User.find(2), dates).size
  end
end
