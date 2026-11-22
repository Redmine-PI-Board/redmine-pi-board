# frozen_string_literal: true

require_relative '../test_helper'

class PiBoardLaneFilterTest < ActiveSupport::TestCase
  Team = Struct.new(:id)
  Person = Struct.new(:id)
  Context = Struct.new(:teams)
  Lane = Struct.new(:principal, :team)

  def alpha = Team.new('Alpha')
  def beta = Team.new('Beta')

  def filter(**)
    PiBoardLaneFilter.new(**)
  end

  def test_nothing_selected_shows_everything
    filter = filter()

    assert_not filter.active?
    assert filter.show_team?(alpha)
    assert filter.show_team?(nil)
    assert filter.show?(Lane.new(Person.new(1), alpha))
    assert filter.show?(Lane.new(nil, nil))
  end

  def test_a_team_selection_shows_only_those_teams_and_hides_no_team
    filter = filter(team_ids: ['Alpha'])

    assert filter.active?
    assert filter.show_team?(alpha)
    assert_not filter.show_team?(beta)
    assert_not filter.show_team?(nil)
    assert filter.show?(Lane.new(Person.new(1), alpha))
    assert_not filter.show?(Lane.new(Person.new(1), beta))
  end

  def test_a_person_selection_shows_only_those_people
    filter = filter(people: ['2'])

    assert filter.show?(Lane.new(Person.new(2), alpha))
    assert_not filter.show?(Lane.new(Person.new(3), alpha))
    assert_not filter.show?(Lane.new(nil, alpha))
  end

  def test_the_unassigned_lanes_are_a_choice_of_their_own
    filter = filter(people: [PiBoardLaneFilter::UNASSIGNED])

    assert filter.show?(Lane.new(nil, alpha))
    assert_not filter.show?(Lane.new(Person.new(2), alpha))
  end

  def test_teams_and_people_must_both_match
    filter = filter(team_ids: ['Alpha'], people: ['2'])

    assert filter.show?(Lane.new(Person.new(2), alpha))
    assert_not filter.show?(Lane.new(Person.new(2), beta))
    assert_not filter.show?(Lane.new(Person.new(3), alpha))
  end

  def test_the_filter_comes_from_the_parameters_and_unknown_teams_are_ignored
    context = Context.new([alpha, beta])

    filter = PiBoardLaneFilter.from_params({ teams: %w[Beta Nope], people: %w[5 unassigned] }, context)

    assert_equal ['Beta'], filter.team_ids
    assert_equal %w[5 unassigned], filter.people
  end

  def test_missing_parameters_give_an_inactive_filter
    assert_not PiBoardLaneFilter.from_params({}, Context.new([alpha])).active?
    assert_not PiBoardLaneFilter.from_params({ teams: [''] }, Context.new([alpha])).active?
  end

  def test_the_parameters_keep_only_what_is_set
    assert_equal({}, filter.to_params)
    assert_equal({ teams: ['Alpha'] }, filter(team_ids: ['Alpha']).to_params)
    assert_equal({ teams: ['Alpha'], people: ['2'] }, filter(team_ids: ['Alpha'], people: [2]).to_params)
    assert_equal({ everyone: '1' }, filter(everyone: true).to_params)
  end

  def test_everyone_comes_from_the_address_and_is_no_lane_selection
    context = Context.new([alpha])

    assert PiBoardLaneFilter.from_params({ everyone: '1' }, context).everyone?
    assert_not PiBoardLaneFilter.from_params({ everyone: 'yes' }, context).everyone?
    assert_not PiBoardLaneFilter.from_params({}, context).everyone?
    assert_not filter(everyone: true).active?
  end
end
