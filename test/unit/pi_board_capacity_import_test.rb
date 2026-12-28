# frozen_string_literal: true

require_relative '../test_helper'

# Importing the capacities of a PI from a spreadsheet.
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

  # [kind, row, text] of every warning.
  def warnings(import)
    import.warnings.map { |warning| [warning.kind, warning.row, warning.text] }
  end

  def test_the_columns_are_the_iterations_in_date_order_and_others_are_ignored
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2', 'Capa IT 6']])

    assert_equal({ 1 => @i1.id, 2 => @i2.id, 6 => nil }, result.columns.transform_values { |iteration| iteration&.id })
  end

  def test_values_by_login_with_a_decimal_point_or_comma_rounded_to_two_decimals
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6.075 7,5], ['dlopper', '0', '']])

    assert_equal [['jsmith', @i1.id, nil, 6.08], ['jsmith', @i2.id, nil, 7.5], ['dlopper', @i1.id, nil, 0.0]], changes(result)
    assert_equal [:missing], result.warnings.map(&:kind) # User Misc is not in the file
  end

  def test_a_column_capa_it_0_is_ignored
    result = import([['Redmine User', 'Capa IT 0', 'Capa IT 2'], %w[jsmith 4 5]])

    assert_equal({ 0 => nil, 2 => @i2.id }, result.columns.transform_values { |iteration| iteration&.id })
    assert_equal [['jsmith', @i2.id, nil, 5.0]], changes(result)
  end

  # A version's due date is optional; an iteration without one has no place in
  # the date order and comes last.
  # A PI of three iterations whose first one has lost its due date.
  def first_iteration_without_due_date
    @i3 = Version.create!(project: @project, name: '2026-PI4-I3', effective_date: '2026-11-15')
    @i1.update!(effective_date: nil)
    @context = PiBoardContext.new(Project.find(@project.id), settings: @context.settings) # versions are cached per project
    @capacities = PiBoardCapacities.new(@context, @context.pi('2026-PI4'))
  end

  def test_an_iteration_without_a_due_date_is_the_last_column
    first_iteration_without_due_date
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2', 'Capa IT 3'], %w[jsmith 4 5 6]])

    assert_equal({ 1 => @i2.id, 2 => @i3.id, 3 => @i1.id }, result.columns.transform_values(&:id))
  end

  def test_the_template_has_a_column_for_an_iteration_without_a_due_date
    first_iteration_without_due_date
    @capacities.update('2' => { @i1.id.to_s => '3', @i2.id.to_s => '8' })
    csv = CSV.parse(PiBoardCapacityTemplate.new(@capacities).to_csv)

    assert_equal ['Redmine User', 'Capa IT 1', 'Capa IT 2', 'Capa IT 3'], csv.first
    assert_includes csv, ['jsmith', '8', nil, '3']
  end

  def test_a_person_by_name_if_exactly_one_person_has_it
    result = import([['Redmine User', 'Capa IT 1'], ['Dave Lopper', '5']])

    assert_equal [['dlopper', @i1.id, nil, 5.0]], changes(result)
  end

  def test_unknown_ambiguous_and_teamless_people_and_bad_values_are_warnings_with_the_reason
    User.find(8).update!(firstname: 'Dave', lastname: 'Lopper', custom_field_values: {}) # a second "Dave Lopper"
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[nobody 5 5], ['Dave Lopper', '5', '5'], %w[admin 5 5],
                     %w[jsmith five -2], ['', '5', '5'], %w[rhill 5 5]])

    assert_empty result.changes
    kinds_and_rows = result.warnings.map { |warning| [warning.kind, warning.row] }
    assert_equal [[:unknown, 2], [:unknown, 6], [:unknown, 7], [:invalid, 5], [:invalid, 5], [:skipped, 3], [:skipped, 4],
                  [:missing, nil]], kinds_and_rows
    texts = result.warnings.map(&:text)
    assert_match(/"nobody" is unknown: no Redmine user/, texts[0])
    assert_match(/no login or name/, texts[1])
    assert_match(/"rhill" is a Redmine user but not a person of this board/, texts[2])
    assert_match(/"five" is no number/, texts[3])
    assert_match(/"-2" is no number/, texts[4])
    assert_match(/several people/, texts[5])
    assert_match(/has no team/, texts[6])
  end

  # The board of whoever may not see the teams of people has none, but the import does not take more people for it.
  def test_people_without_a_team_get_no_capacity_either_when_the_user_may_not_see_the_teams
    UserCustomField.find_by!(name: 'Team').update!(visible: false)
    User.current = User.find(2)
    @context = PiBoardContext.new(@project, settings: PiBoardSettings.new(@context.settings.to_h))
    @capacities = PiBoardCapacities.new(@context, @context.pi('2026-PI4'))
    result = import([['Redmine User', 'Capa IT 1'], %w[jsmith 5], %w[admin 5]])

    assert_not @context.person_lanes?
    assert_equal [['jsmith', @i1.id, nil, 5.0]], changes(result)
    assert_includes warnings(result), [:skipped, 3, 'Redmine Admin gets no capacity from an import; ask an administrator why']
  ensure
    User.current = nil
  end

  def test_people_of_the_board_missing_from_the_file_are_one_warning
    result = import([['Redmine User', 'Capa IT 1'], %w[jsmith 5]])

    assert_equal [[:missing, nil, '2 people of the board are not in the file and keep their capacities: Dave Lopper, User Misc']],
                 warnings(result)
  end

  def test_a_second_row_of_a_person_and_a_row_without_values_are_skipped
    result = import([['Redmine User', 'Capa IT 1'], %w[jsmith 5], ['John Smith', '7'], ['dlopper', ''], %w[miscuser8 1]])

    assert_equal [['jsmith', @i1.id, nil, 5.0], ['miscuser8', @i1.id, nil, 1.0]], changes(result)
    assert_equal [[:skipped, 3, 'John Smith is in row 2 already; this row is skipped'],
                  [:skipped, 4, 'Dave Lopper has no values']], warnings(result)
  end

  def test_set_capacities_kept_in_fill_mode_are_one_warning_per_person
    @capacities.update('2' => { @i1.id.to_s => '8', @i2.id.to_s => '8' })
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7], %w[dlopper 5 5], %w[miscuser8 1 1]])

    assert_includes warnings(result), [:skipped, 2, 'John Smith: 2026-PI4-I1, 2026-PI4-I2 already set, kept (only empty capacities are filled)']
    assert_empty import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7], %w[dlopper 5 5], %w[miscuser8 1 1]],
                        overwrite: true).warnings
  end

  def test_people_whose_values_are_already_set_are_unchanged
    @capacities.update('2' => { @i1.id.to_s => '8' })
    result = import([['Redmine User', 'Capa IT 1'], %w[jsmith 8], %w[dlopper 5]])

    assert_equal ['jsmith'], result.unchanged.map(&:login)
  end

  def test_fill_only_keeps_set_capacities_and_overwrite_changes_them
    @capacities.update('2' => { @i1.id.to_s => '8' })
    rows = [['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7]]

    assert_equal [['jsmith', @i2.id, nil, 7.0]], changes(import(rows))
    assert_equal [['jsmith', @i1.id, 8.0, 6.0], ['jsmith', @i2.id, nil, 7.0]], changes(import(rows, overwrite: true))
  end

  def test_a_zero_overwrites_a_set_capacity_like_any_number
    @capacities.update('2' => { @i1.id.to_s => '8' })

    assert_equal [['jsmith', @i1.id, 8.0, 0.0]], changes(import([['Redmine User', 'Capa IT 1'], %w[jsmith 0]], overwrite: true))
  end

  def test_an_empty_cell_never_clears_and_an_unchanged_value_is_no_change
    @capacities.update('2' => { @i1.id.to_s => '8' })

    assert_empty changes(import([['Redmine User', 'Capa IT 1'], ['jsmith', ''], ['jsmith', '8']], overwrite: true))
  end

  def test_the_header_may_come_after_title_rows
    result = import([['Capacities PI 4'], [], ['Redmine User', 'Capa IT 1'], %w[jsmith 4]])

    assert_equal [['jsmith', @i1.id, nil, 4.0]], changes(result)
  end

  def test_a_badly_formatted_file_is_a_warning_and_imports_nothing
    [[%w[Name Days], %w[jsmith 4]], [['Redmine User', 'Days'], %w[jsmith 4]]].each do |rows|
      result = import(rows)

      assert_empty result.changes
      assert_equal [:format], result.warnings.map(&:kind)
    end
    assert_equal [[:format, nil, 'unreadable']], warnings(PiBoardCapacityImport.new(@capacities, [], file_problem: 'unreadable'))
  end

  def test_of_two_columns_with_the_same_number_the_first_is_read
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 1'], %w[jsmith 4 9], %w[dlopper 1 1], %w[miscuser8 1 1]])

    assert_equal [['jsmith', @i1.id, nil, 4.0], ['dlopper', @i1.id, nil, 1.0], ['miscuser8', @i1.id, nil, 1.0]], changes(result)
    assert_equal [[:format, nil, 'The column "Capa IT 1" is in the file more than once; only the first one is read.']], warnings(result)
  end

  def test_save_writes_the_changes_and_never_an_issue
    issues = Issue.maximum(:updated_on)
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 7], %w[dlopper 5 5]])

    assert_equal 4, result.save.size
    assert_equal 7.0, @capacities.of(User.find(2), @capacities.pi.iterations.last)
    assert_equal issues, Issue.maximum(:updated_on)
  end

  # Best effort: a value Redmine refuses is a warning, the other values are saved.
  def test_save_keeps_what_it_can_and_warns_about_a_refused_value
    result = import([['Redmine User', 'Capa IT 1', 'Capa IT 2'], %w[jsmith 6 20000], %w[dlopper 5 5], %w[miscuser8 1 1]])

    assert_equal 5, result.save.size
    assert_equal 6.0, @capacities.of(User.find(2), @i1)
    assert_nil @capacities.of(User.find(2), @i2)
    assert_equal [[:invalid, 2]], result.warnings.map { |warning| [warning.kind, warning.row] }
    assert_match(/John Smith, 2026-PI4-I2: Days must be less than 10000/, result.warnings.first.text)
  end

  def test_every_kind_of_warning_has_a_heading
    PiBoardCapacityImport::KINDS.each { |kind| assert I18n.exists?(:"label_pi_board_import_warnings_#{kind}", :en), kind }
  end

  def test_the_template_has_the_layout_of_the_import
    @capacities.update('2' => { @i1.id.to_s => '8' })
    csv = CSV.parse(PiBoardCapacityTemplate.new(@capacities).to_csv)

    assert_equal ['Redmine User', 'Capa IT 1', 'Capa IT 2'], csv.first
    assert_includes csv, ['jsmith', '8', nil]
    assert_equal [['jsmith', @i1.id, 8.0, 6.0]], changes(import(csv.map { |row| row.map(&:to_s) }.tap { |rows| rows.find { |r| r[0] == 'jsmith' }[1] = '6' }, overwrite: true))
  end
end
