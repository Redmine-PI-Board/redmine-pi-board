require_relative '../test_helper'

class PiBoardContextTest < ActiveSupport::TestCase
  fixtures :projects, :versions, :trackers, :projects_trackers, :custom_fields

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
  end

  # A fresh project each time: Project caches its shared versions.
  def context(values = {})
    PiBoardContext.new(Project.find(@project.id), settings: PiBoardSettings.new(values))
  end

  def version(name, due, project: @project, **attrs)
    Version.create!(project: project, name: name, effective_date: due, **attrs)
  end

  def test_versions_are_grouped_by_pi_and_ordered_by_iteration
    version '2026-PI4-I2', '2026-11-01'
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I10', '2027-01-10'
    version '2026-PI3-I1', '2026-08-02'
    version '2026-PI5-I1', nil
    version 'Release 1.0', '2026-12-24'

    pis = context.pis

    assert_equal %w[2026-PI3 2026-PI4 2026-PI5], pis.map(&:name)
    pis = pis.first(2)
    assert_equal [1, 2, 10], pis.last.iterations.map(&:number)
    assert_equal %w[2026-PI4-I1 2026-PI4-I2 2026-PI4-I10], pis.last.iterations.map(&:name)
  end

  def test_shared_versions_count_but_unshared_ones_of_other_projects_do_not
    version '2026-PI4-I1', '2026-10-18', project: Project.find(2), sharing: 'system'
    version '2026-PI4-I2', '2026-11-01', project: Project.find(2), sharing: 'none'

    assert_equal ['2026-PI4-I1'], context.pi('2026-PI4').iterations.map(&:name)
  end

  def test_duplicate_iteration_names_count_once
    shared = version '2026-PI4-I1', '2026-10-11', project: Project.find(2), sharing: 'system'
    own = version '2026-PI4-I1', '2026-10-18'

    iterations = context.pi('2026-PI4').iterations
    assert_equal [own], iterations.map(&:version), 'the project\'s own version wins'

    own.destroy
    assert_equal [shared], context.pi('2026-PI4').iterations.map(&:version)
  end

  def test_iteration_dates_follow_the_previous_iteration
    version '2026-PI4-I1', '2026-10-18'
    version '2026-PI4-I2', '2026-11-08'   # three weeks
    version '2026-PI4-I3', '2026-11-22'   # two weeks

    iterations = context('pi_start_dates' => { '2026-PI4' => '2026-10-05' }).pi('2026-PI4').iterations

    assert_equal [Date.new(2026, 10, 5), Date.new(2026, 10, 19), Date.new(2026, 11, 9)], iterations.map(&:start_date)
    assert_equal [Date.new(2026, 10, 18), Date.new(2026, 11, 8), Date.new(2026, 11, 22)], iterations.map(&:end_date)
  end

  def test_first_iteration_without_pi_start_date_has_no_start
    version '2026-PI4-I1', '2026-10-18'
    assert_nil context.pi('2026-PI4').iterations.first.start_date
  end

  def test_start_date_field_wins
    field = VersionCustomField.create!(name: 'Start', field_format: 'date')
    first = version '2026-PI4-I1', '2026-10-18'
    first.custom_field_values = { field.id => '2026-10-01' }
    first.save!
    version '2026-PI4-I2', '2026-11-01'

    iterations = context('iteration_start_field_id' => field.id.to_s,
                         'pi_start_dates' => { '2026-PI4' => '2026-10-05' }).pi('2026-PI4').iterations

    assert_equal [Date.new(2026, 10, 1), Date.new(2026, 10, 19)], iterations.map(&:start_date)
    assert_equal Date.new(2026, 10, 1), context('iteration_start_field_id' => field.id.to_s).pi('2026-PI4').start_date
  end

  def test_locked_and_closed_iterations
    version '2026-PI4-I1', '2026-10-18', status: 'closed'
    version '2026-PI4-I2', '2026-11-01', status: 'locked'
    version '2026-PI4-I3', '2026-11-15'

    assert_equal [true, true, false], context.pi('2026-PI4').iterations.map(&:locked?)
  end

  def test_custom_pattern_and_any_number_of_iterations
    (1..6).each { |n| version "PI 7 / #{n}", Date.new(2027, 1, 1) + (n * 14) }

    pi = context('iteration_pattern' => '\A(?<pi>PI \d+) / (?<iteration>\d+)\z').pi('PI 7')

    assert_equal (1..6).to_a, pi.iterations.map(&:number)
  end

  def test_no_pis_with_an_invalid_pattern
    version '2026-PI4-I1', '2026-10-18'
    assert_empty context('iteration_pattern' => '(?<pi>').pis
  end

  def test_trackers
    ctx = context('tracker_roles' => { '1' => 'task', '3' => 'task', '2' => 'feature' })

    assert_equal [2], ctx.feature_trackers.map(&:id)
    assert_equal [1, 3], ctx.task_trackers.map(&:id).sort
  end
end
