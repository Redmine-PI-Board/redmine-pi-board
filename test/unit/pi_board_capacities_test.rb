# frozen_string_literal: true

require_relative '../test_helper'

# Capacity per person and iteration, summed per team.
class PiBoardCapacitiesTest < ActiveSupport::TestCase
  # Active members of project 1 and its subprojects: Dave Lopper (3) and John
  # Smith (2) in team Red, User Misc (8) in team Blue, Redmine Admin (1) in none.
  def setup
    @project = Project.find(1)
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                          is_for_all: true, trackers: Tracker.all)
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    { 2 => 'Red', 3 => 'Red', 8 => 'Blue' }.each do |id, team|
      User.find(id).update!(custom_field_values: { person_field.id => team })
    end
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @other = Version.create!(project: @project, name: '2026-PI5-I1', effective_date: '2027-01-10')
    @context = PiBoardContext.new(@project, settings: PiBoardSettings.new(
      'team_field_id' => team_field.id.to_s, 'person_team_field_id' => person_field.id.to_s
    ))
    @pi = @context.pi('2026-PI4')
    @capacities = PiBoardCapacities.new(@context, @pi)
  end

  def iteration(version)
    @pi.iterations.find { |iteration| iteration.id == version.id }
  end

  def team(name)
    @context.teams.find { |team| team.name == name }
  end

  def test_capacity_of_a_person_is_not_set_by_default
    assert_nil @capacities.of(User.find(2), iteration(@i1))
  end

  def test_update_saves_days_per_person_and_iteration
    errors = @capacities.update('2' => { @i1.id.to_s => '8', @i2.id.to_s => '7.5' }, '3' => { @i1.id.to_s => '0' })

    assert_empty errors
    assert_equal 8.0, @capacities.of(User.find(2), iteration(@i1))
    assert_equal 7.5, @capacities.of(User.find(2), iteration(@i2))
    assert_equal 0.0, @capacities.of(User.find(3), iteration(@i1)), 'zero is a capacity, not "not set"'
    assert_nil @capacities.of(User.find(3), iteration(@i2))
  end

  def test_blank_removes_a_capacity_and_missing_values_are_kept
    @capacities.update('2' => { @i1.id.to_s => '8', @i2.id.to_s => '6' })

    assert_empty @capacities.update('2' => { @i1.id.to_s => ' ' })
    assert_nil @capacities.of(User.find(2), iteration(@i1))
    assert_equal 6.0, @capacities.of(User.find(2), iteration(@i2))
  end

  def test_team_capacity_is_the_sum_of_its_people
    @capacities.update('2' => { @i1.id.to_s => '8' }, '3' => { @i1.id.to_s => '4.5' }, '1' => { @i1.id.to_s => '3' })

    assert_equal 12.5, @capacities.of_team(team('Red'), iteration(@i1))
    assert_nil @capacities.of_team(team('Blue'), iteration(@i1)), 'nobody in the team has a capacity'
    assert_nil @capacities.of_team(team('Red'), iteration(@i2))
    assert_equal 3.0, @capacities.of_team(nil, iteration(@i1)), 'people without a team'
  end

  def test_invalid_values_are_reported_and_nothing_is_saved
    errors = @capacities.update('2' => { @i1.id.to_s => '8' }, '3' => { @i1.id.to_s => 'a lot', @i2.id.to_s => '-1' })

    assert_equal 2, errors.size
    assert_match(/Dave Lopper, 2026-PI4-I1: .*not a number/, errors.first)
    assert_match(/Dave Lopper, 2026-PI4-I2: .*greater than or equal to 0/, errors.last)
    assert_equal 0, PiBoardCapacity.count
  end

  # A decimal comma as in the capacity import (PiBoardDays); a hexadecimal number is none.
  def test_days_are_read_as_the_import_reads_them
    assert_empty @capacities.update('2' => { @i1.id.to_s => '0,5' })
    assert_equal 0.5, @capacities.of(User.find(2), iteration(@i1))

    errors = @capacities.update('3' => { @i1.id.to_s => '0x1A' })
    assert_match(/Dave Lopper, 2026-PI4-I1: .*not a number/, errors.sole)
  end

  def test_only_people_and_iterations_of_the_board_are_saved
    errors = @capacities.update('4' => { @i1.id.to_s => '8' },          # no member
                                '5' => { @i1.id.to_s => '8' },          # locked
                                '2' => { @other.id.to_s => '8' })       # another PI

    assert_empty errors
    assert_equal 0, PiBoardCapacity.count
  end

  def test_capacities_go_with_their_user_and_version
    @capacities.update('2' => { @i1.id.to_s => '8', @i2.id.to_s => '8' }, '3' => { @i1.id.to_s => '8' })

    @i2.destroy
    assert_equal 2, PiBoardCapacity.count
    User.find(3).destroy
    assert_equal [2], PiBoardCapacity.pluck(:user_id)
  end

  def test_a_capacity_with_more_than_two_decimals_is_refused_with_the_reason
    errors = @capacities.update('3' => { @i1.id.to_s => '0.333' })

    assert_equal "Dave Lopper, 2026-PI4-I1: #{I18n.t(:text_pi_board_days_too_fine)}", errors.sole
    assert_equal 0, PiBoardCapacity.count
  end
end
