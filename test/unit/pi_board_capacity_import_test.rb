# frozen_string_literal: true

require_relative '../test_helper'

# PB-508: importing the capacities of a PI from the customer's simplified sheet.
class PiBoardCapacityImportTest < ActiveSupport::TestCase
  # As in PiBoardCapacitiesTest: jsmith (2) and dlopper (3) in team Red, User Misc
  # (8) in team Blue, admin (1) without a team; the PI has two iterations.
  def setup
    @project = Project.find(1)
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                          is_for_all: true, trackers: Tracker.all)
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    { 2 => 'Red', 3 => 'Red', 8 => 'Blue' }.each { |id, team| User.find(id).update!(custom_field_values: { person_field.id => team }) }
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01')
    @context = PiBoardContext.new(@project, settings: PiBoardSettings.new(
      'team_field_id' => team_field.id.to_s, 'person_team_field_id' => person_field.id.to_s
    ))
    @capacities = PiBoardCapacities.new(@context, @context.pi('2026-PI4'))
  end

  def import(rows, overwrite: false)
    PiBoardCapacityImport.new(@capacities, rows, overwrite: overwrite)
  end

  def changes(import)
    import.changes.map { |change| [change.user.login, change.iteration.id, change.old, change.new] }
  end

  def test_the_columns_are_the_iterations_in_date_order_and_others_are_ignored
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2', 'Capa IT 6']])

    assert result.layout?
    assert_equal({ 1 => @i1.id, 2 => @i2.id, 6 => nil }, result.columns.transform_values { |iteration| iteration&.id })
  end

  def test_values_by_login_with_a_decimal_point_or_comma_rounded_to_two_decimals
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6.075 7,5], ['dlopper', '0', '']])

    assert_equal [['jsmith', @i1.id, nil, 6.08], ['jsmith', @i2.id, nil, 7.5], ['dlopper', @i1.id, nil, 0.0]], changes(result)
    assert_empty result.problems
  end

  def test_a_person_by_name_if_exactly_one_person_has_it
    result = import([['Redmine User', 'Capa IT 1'], ['Dave Lopper', '5']])

    assert_equal [['dlopper', @i1.id, nil, 5.0]], changes(result)
  end

  def test_unknown_ambiguous_and_teamless_people_and_bad_values_are_listed_with_the_reason
    User.find(8).update!(firstname: 'Dave', lastname: 'Lopper', custom_field_values: {}) # a second "Dave Lopper"
    result = import([['Redmine User', 'Capa IT 1'], ['nobody', '5'], ['Dave Lopper', '5'], ['admin', '5'], ['jsmith', 'five'],
                     ['jsmith', '-2']])

    assert_empty result.changes
    assert_equal [2, 3, 4, 5, 6], result.problems.map(&:row)
    texts = result.problems.map(&:text)
    assert_match(/no person of the board.*nobody/, texts[0])
    assert_match(/several people/, texts[1])
    assert_match(/has no team/, texts[2])
    assert_match(/"five" is no number/, texts[3])
    assert_match(/"-2" is no number/, texts[4])
  end

  def test_fill_only_keeps_set_capacities_and_overwrite_changes_them
    @capacities.update('2' => { @i1.id.to_s => '8' })
    rows = [['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7]]

    assert_equal [['jsmith', @i2.id, nil, 7.0]], changes(import(rows))
    assert_equal [['jsmith', @i1.id, 8.0, 6.0], ['jsmith', @i2.id, nil, 7.0]], changes(import(rows, overwrite: true))
  end

  def test_an_empty_cell_never_clears_and_an_unchanged_value_is_no_change
    @capacities.update('2' => { @i1.id.to_s => '8' })

    assert_empty changes(import([['Redmine User', 'Capa IT 1'], ['jsmith', ''], ['jsmith', '8']], overwrite: true))
  end

  def test_the_header_may_come_after_title_rows
    result = import([['Capacities PI 4'], [], ['Redmine User', 'Capa IT 1'], %w[jsmith 4]])

    assert_equal [['jsmith', @i1.id, nil, 4.0]], changes(result)
  end

  def test_without_the_header_the_layout_is_wrong
    assert_not import([%w[Name Days], %w[jsmith 4]]).layout?
  end

  def test_save_writes_all_changes_at_once_and_never_an_issue
    issues = Issue.maximum(:updated_on)
    saved = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7], %w[dlopper 5 5]]).save

    assert_equal 4, saved
    assert_equal 7.0, @capacities.of(User.find(2), @capacities.pi.iterations.last)
    assert_equal issues, Issue.maximum(:updated_on)
  end

  def test_the_template_has_the_layout_of_the_import
    @capacities.update('2' => { @i1.id.to_s => '8' })
    csv = CSV.parse(PiBoardCapacityTemplate.new(@capacities).to_csv)

    assert_equal ['Redmine User', 'Capa IT 1', 'Capa IT 2'], csv.first
    assert_includes csv, ['jsmith', '8', nil]
    assert_equal [['jsmith', @i1.id, 8.0, 6.0]], changes(import(csv.map { |row| row.map(&:to_s) }.tap { |rows| rows.find { |r| r[0] == 'jsmith' }[1] = '6' }, overwrite: true))
  end
end
