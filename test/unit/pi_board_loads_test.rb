# frozen_string_literal: true

require_relative '../test_helper'

# Load against capacity per team cell, person and team header.
class PiBoardLoadsTest < ActiveSupport::TestCase
  # Dave Lopper (3) and John Smith (2) are in team Red, User Misc (8) in team
  # Blue, Redmine Admin (1) in none.
  def setup
    @project = Project.find(1)
    @team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                           is_for_all: true, trackers: Tracker.all)
    @remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true,
                                          trackers: Tracker.all)
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    { 2 => 'Red', 3 => 'Red', 8 => 'Blue' }.each do |id, team|
      User.find(id).update!(custom_field_values: { person_field.id => team })
    end
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18',
                          sharing: 'descendants')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @context = PiBoardContext.new(@project, settings: PiBoardSettings.new(
      'tracker_roles' => { '1' => 'task' }, 'team_field_id' => @team_field.id.to_s,
      'person_team_field_id' => person_field.id.to_s, 'remaining_estimate_field_id' => @remaining.id.to_s
    ))
    @pi = @context.pi('2026-PI4')
    @tasks = []
  end

  def task(days, version: @i1, team: 'Red', remaining: nil, project: @project, **attrs)
    @tasks << Issue.generate!(project: project, tracker_id: 1, fixed_version: version,
                              estimated_hours: days && days * 8,
                              custom_field_values: { @team_field.id => team, @remaining.id => remaining && remaining * 8 },
                              **attrs)
    @tasks.last
  end

  def loads
    PiBoardLoads.new(@context, @tasks, PiBoardCapacities.new(@context, @pi))
  end

  def iteration(version = @i1)
    @pi.iterations.find { |iteration| iteration.id == version.id }
  end

  def team(name)
    @context.teams.find { |team| team.name == name }
  end

  def capacity(user_id, days, version = @i1)
    PiBoardCapacity.create!(user_id: user_id, version: version, days: days)
  end

  def test_load_of_a_task
    closed = IssueStatus.where(is_closed: true).first

    assert_equal 2.0, @context.load_of(task(2))
    assert_equal 0.5, @context.load_of(task(2, remaining: 0.5)), 'unfinished: the remaining estimate'
    assert_equal 2.0, @context.load_of(task(2, remaining: 0.5, status: closed)), 'closed: the estimate'
    assert_equal 0.0, @context.load_of(task(2, remaining: 0)), 'nothing left'
    assert_nil @context.load_of(task(nil))
  end

  def test_a_task_that_may_overlap_loads_only_the_iteration_it_is_planned_in
    overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', is_for_all: true, trackers: Tracker.all)
    @context = PiBoardContext.new(@project, settings: PiBoardSettings.new(
      'tracker_roles' => { '1' => 'task' }, 'team_field_id' => @team_field.id.to_s, 'overlap_field_id' => overlap.id.to_s
    ))
    overlapping = task(3)
    overlapping.update!(custom_field_values: { overlap.id => '1' })

    assert @context.may_overlap?(overlapping)
    assert_equal 3.0, loads.of_team(team('Red'), iteration).days
    assert_equal 0.0, loads.of_team(team('Red'), iteration(@i2)).days
  end

  def test_team_load_sums_the_cards_of_the_cell
    task(2)
    task(3, remaining: 1)
    task(nil)
    task(5, team: 'Blue')
    task(8, version: @i2)
    task(13, version: nil)

    load = loads.of_team(team('Red'), iteration)
    assert_equal 3.0, load.days
    assert_equal 1, load.unestimated
    assert_nil load.capacity
    assert_not load.over?
    assert_equal 8.0, loads.of_team(team('Red'), iteration(@i2)).days
  end

  def test_team_capacity_is_the_sum_of_its_people
    task(13)
    capacity(2, 8)
    capacity(3, 4)

    load = loads.of_team(team('Red'), iteration)
    assert_equal 12.0, load.capacity
    assert load.over?
    assert_not loads.of_team(team('Blue'), iteration).over?
  end

  def test_load_equal_to_the_capacity_is_not_over
    task(8, assigned_to: User.find(2))
    capacity(2, 8)

    assert_not loads.of_person(User.find(2), iteration).over?
  end

  def test_with_a_capacity_of_0_any_work_is_too_much
    capacity(2, 0)
    capacity(3, 0)
    assert_not loads.of_person(User.find(2), iteration).over?, 'no work'
    assert_not loads.of_team(team('Red'), iteration).over?

    task(nil, assigned_to: User.find(2))
    assert loads.of_person(User.find(2), iteration).over?
    assert loads.of_team(team('Red'), iteration).over?

    capacity(8, 1)
    task(nil, team: 'Blue')
    assert_not loads.of_team(team('Blue'), iteration).over?, 'it may fit'
  end

  def test_work_without_a_capacity_is_marked_once_anybody_in_the_pi_has_one
    john = User.find(2)
    task(1, assigned_to: john)
    assert_not loads.of_person(john, iteration).unset?, 'the PI is planned without capacities'

    capacity(3, 8, @i2)
    assert loads.of_person(john, iteration).unset?
    assert_not loads.of_person(john, iteration).over?
    assert_not loads.of_person(john, iteration(@i2)).unset?, 'no work'
    assert_not loads.of_team(team('Red'), iteration).unset?, 'the people of a team are marked, not the team'

    task(nil, assigned_to: User.find(3))
    assert loads.of_person(User.find(3), iteration).unset?, 'work without an estimate'

    capacity(2, 1)
    assert_not loads.of_person(john, iteration).unset?
  end

  # The iterations may be versions that another board plans with, too.
  def test_the_capacity_of_somebody_who_is_not_on_the_board_marks_nothing
    task(1, assigned_to: User.find(2))
    capacity(User.generate!.id, 8)

    assert_not loads.of_person(User.find(2), iteration).unset?
  end

  def test_person_load_sums_the_cards_assigned_to_the_person
    task(2, assigned_to: User.find(2))
    task(3, assigned_to: User.find(2), team: 'Blue')
    task(5, assigned_to: User.find(3))
    task(1)
    capacity(2, 4)

    load = loads.of_person(User.find(2), iteration)
    assert_equal 5.0, load.days
    assert_equal 4.0, load.capacity
    assert load.over?
    assert_equal 0.0, loads.of_person(User.find(2), iteration(@i2)).days
  end

  def test_team_header_sums_the_lanes_below_it
    task(2, assigned_to: User.find(2))                 # lane of John Smith, Red
    task(3, assigned_to: User.find(2), team: 'Blue')   # still his lane, whatever the issue's team
    task(5, team: 'Red')                               # "Unassigned" of Red
    subproject = Project.find(5)                       # User Misc and Redmine Admin are members there
    task(8, assigned_to: User.find(8), team: 'Red', project: subproject)   # lane of User Misc, Blue
    task(1, assigned_to: User.find(1), team: 'Red', project: subproject)   # lane of Redmine Admin, no team
    task(4, team: 'Blue').update_column(:assigned_to_id, 4)   # no member any more: by the issue's team
    capacity(2, 6)

    assert_equal 10.0, loads.of_team_lanes(team('Red'), iteration).days
    assert_equal 6.0, loads.of_team_lanes(team('Red'), iteration).capacity
    assert_equal 12.0, loads.of_team_lanes(team('Blue'), iteration).days
    assert_equal 1.0, loads.of_team_lanes(nil, iteration).days
  end

  def test_load_of_any_cards
    load = loads.of_tasks([task(2), task(nil)])

    assert_equal [2.0, nil, 1], [load.days, load.capacity, load.unestimated]
  end

  def test_a_load_that_adds_up_to_the_capacity_is_not_over
    3.times { task(0.1, assigned_to: User.find(2)) }
    capacity(2, 0.3)

    assert_not loads.of_person(User.find(2), iteration).over?
  end
end
