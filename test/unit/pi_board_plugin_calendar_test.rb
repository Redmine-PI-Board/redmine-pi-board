# frozen_string_literal: true

require_relative '../test_helper'

# The plugin's own calendar as the source of a board's PIs and iterations.
class PiBoardPluginCalendarTest < ActiveSupport::TestCase
  def iteration(pi, number, end_date, **attrs)
    PiBoardIteration.create!(pi: pi, number: number, end_date: end_date, **attrs)
  end

  def context(values = {})
    PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new({ 'iteration_calendar' => 'plugin' }.merge(values)))
  end

  def test_pis_come_from_the_plugin_and_not_from_the_versions
    Version.create!(project: Project.find(1), name: '2026-PI3-I1', effective_date: '2026-08-02')
    iteration '2026-PI5', 1, '2027-01-22'
    iteration '2026-PI4', 2, '2026-11-27'
    iteration '2026-PI4', 1, '2026-11-13', start_date: '2026-11-02'

    pis = context.pis

    assert_equal %w[2026-PI4 2026-PI5], pis.map(&:name), 'earliest first'
    assert_equal %w[2026-PI4-I1 2026-PI4-I2], pis.first.iterations.map(&:name)
    assert pis.first.iterations.all?(&:plugin?)
    assert_equal ['2026-PI3'], PiBoardContext.new(Project.find(1), settings: PiBoardSettings.new(nil)).pis.map(&:name),
                 'the versions calendar is unchanged'
  end

  # The defaults: a blank start date is the day after the previous iteration, also across PIs.
  def test_an_iteration_without_start_date_starts_after_the_previous_one
    iteration '2026-PI4', 1, '2026-11-13', start_date: '2026-11-02'
    iteration '2026-PI4', 2, '2026-11-27'
    iteration '2026-PI5', 1, '2027-01-22', start_date: '2027-01-11'
    iteration '2026-PI5', 2, '2027-02-05'

    four, five = context.pis

    assert_equal [Date.new(2026, 11, 2), Date.new(2026, 11, 14)], four.iterations.map(&:start_date)
    assert_equal [Date.new(2026, 11, 13), Date.new(2026, 11, 27)], four.iterations.map(&:end_date)
    assert_equal [Date.new(2027, 1, 11), Date.new(2027, 1, 23)], five.iterations.map(&:start_date)
    assert_equal Date.new(2026, 11, 2)..Date.new(2026, 11, 13), four.iterations.first.dates
  end

  def test_the_first_iteration_without_start_date_follows_the_previous_pi
    iteration '2026-PI4', 1, '2026-11-13'
    iteration '2026-PI5', 1, '2027-01-22'

    four, five = context.pis

    assert_nil four.iterations.first.start_date, 'nothing before it'
    assert_equal Date.new(2026, 11, 14), five.iterations.first.start_date
  end

  def test_a_day_belongs_to_the_iteration_that_runs_or_ended_last
    iteration '2026-PI4', 1, '2026-11-13', start_date: '2026-11-02'
    iteration '2026-PI4', 2, '2026-11-27', start_date: '2026-11-16'
    pi = context.pi('2026-PI4')

    days = %w[2026-11-01 2026-11-02 2026-11-13 2026-11-14 2026-11-16 2026-11-27 2026-11-28]
    assert_equal [nil, 1, 1, 1, 2, 2, nil], days.map { |day| pi.iteration_on(Date.iso8601(day))&.number }
    assert_nil PiBoardCalendar::Pi.new(name: 'without iterations', iterations: []).iteration_on(Date.new(2026, 11, 2))
  end

  def test_an_iteration_is_open_unless_locked
    iteration '2026-PI4', 1, '2026-11-13', locked: true
    iteration '2026-PI4', 2, '2026-11-27'

    assert_equal [true, false], context.pi('2026-PI4').iterations.map(&:locked?)
  end

  # A setup with PI, PI year and iteration in issue custom fields.
  def test_a_task_is_in_the_iteration_of_its_fields
    trackers = Tracker.all
    year = IssueCustomField.create!(name: 'PI Year', field_format: 'string', is_for_all: true, trackers: trackers)
    pi = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true, trackers: trackers)
    number = IssueCustomField.create!(name: 'Iteration', field_format: 'int', is_for_all: true, trackers: trackers)
    second = iteration '2026-PI4', 2, '2026-11-27'
    context = context('iteration_source' => 'custom_field', 'pi_field_id' => pi.id.to_s,
                      'pi_year_field_id' => year.id.to_s, 'iteration_field_id' => number.id.to_s)
    issue = Issue.find(1)
    issue.custom_field_values = { year.id => '2026', pi.id => '4', number.id => '2' }
    issue.save!

    assert_equal second, context.iteration_of(issue.reload).record
    assert_equal({ 'custom_field_values' => { number.id.to_s => '2', year.id.to_s => '2026', pi.id.to_s => '4' } },
                 context.iteration_attributes(context.pi('2026-PI4').iterations.first))
  end
end
