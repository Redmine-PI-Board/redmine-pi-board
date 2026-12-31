# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../support/pi_board_backlog_board'

class PiBoardSettingsTest < ActiveSupport::TestCase
  include PiBoardBacklogSupport

  # A refresh of the board that overlaps a save of the settings: it read them
  # before the save and asks again after Redmine has dropped what it kept.
  def test_the_settings_are_read_past_the_query_cache
    with_settings(plugin_redmine_pi_board: { 'hours_per_day' => '8' }) do
      ActiveRecord::Base.cache do
        Setting.clear_cache
        assert_in_delta 8, PiBoardSettings.current.hours_per_day
        # Another request saves them, which leaves the query cache of this one as it is.
        ActiveRecord::Base.uncached(dirties: false) { Setting.plugin_redmine_pi_board = { 'hours_per_day' => '6' } }
        Setting.clear_cache

        assert_in_delta 6, PiBoardSettings.current.hours_per_day
      end
    end
  end

  def test_tracker_roles
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'task', '4' => '' })

    assert_equal [2], settings.feature_tracker_ids
    assert_equal [1, 3], settings.task_tracker_ids.sort
    assert_not_includes settings.configuration_errors, :text_pi_board_trackers_missing
  end

  def test_absence_trackers_have_no_other_role
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' })

    assert_equal [3], settings.absence_tracker_ids
    assert_not_includes settings.task_tracker_ids + settings.feature_tracker_ids, 3
    assert_empty PiBoardSettings.new(nil).absence_tracker_ids
  end

  def test_new_absences_get_the_first_absence_tracker_of_the_absence_project
    values = { 'tracker_roles' => { '2' => 'absence', '3' => 'absence' }, 'absence_project_id' => '1' }

    assert_equal Project.find(1), PiBoardSettings.new(values).absence_project
    assert_equal Tracker.find(2), PiBoardSettings.new(values).absence_tracker

    Project.find(1).trackers.delete(Tracker.find(2))
    assert_equal Tracker.find(3), PiBoardSettings.new(values).absence_tracker
    assert_nil PiBoardSettings.new(values.merge('tracker_roles' => { '2' => 'absence' })).absence_tracker
    assert_nil PiBoardSettings.new(values.except('absence_project_id')).absence_tracker
  end

  def test_absence_project_must_be_active
    Project.find(1).update_column(:status, Project::STATUS_ARCHIVED)
    assert_nil PiBoardSettings.new('absence_project_id' => '1').absence_project
  end

  def test_unknown_roles_are_ignored
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'epic' })
    assert_empty settings.tracker_roles
  end

  def test_a_status_is_planned_completed_or_hidden_on_the_pi_summary
    settings = PiBoardSettings.new('feature_states' => { '1' => 'planned', '2' => 'completed', '3' => 'hidden', '4' => '', '5' => 'odd' })

    assert_equal({ '1' => 'planned', '2' => 'completed', '3' => 'hidden' }, settings.feature_states)
    assert_empty PiBoardSettings.new(nil).feature_states
  end

  def test_not_configured_without_feature_or_task_tracker
    [nil, { 'tracker_roles' => { '1' => 'task' } }, { 'tracker_roles' => { '1' => 'feature' } }].each do |values|
      assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_trackers_missing
    end
  end

  def test_current_reads_the_plugin_setting
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '2' => 'feature' } } do
      assert_equal [2], PiBoardSettings.current.feature_tracker_ids
    end
  end

  def test_default_iteration_pattern
    match = PiBoardSettings.new(nil).iteration_pattern.match('2026-PI4-I2')

    assert_equal '2026-PI4', match[:pi]
    assert_equal '2', match[:iteration]
    assert_nil PiBoardSettings.new(nil).iteration_pattern.match('Release 2.0')
  end

  def test_custom_iteration_pattern
    settings = PiBoardSettings.new('iteration_pattern' => '\\A(?<pi>PI \\d+) / (?<iteration>\\d+)\\z')
    assert_equal 'PI 7', settings.iteration_pattern.match('PI 7 / 3')[:pi]
  end

  def test_invalid_iteration_pattern
    ['(?<pi>', '(?<pi>\\d+)-(?<iter>\\d+)'].each do |source|
      settings = PiBoardSettings.new('iteration_pattern' => source)
      assert_nil settings.iteration_pattern, source
      assert_includes settings.configuration_errors, :text_pi_board_iteration_pattern_invalid
    end
  end

  def test_pi_start_dates_ignore_invalid_dates
    settings = PiBoardSettings.new('pi_start_dates' => { '2026-PI4' => '2026-10-05', '2026-PI5' => 'soon', '2026-PI6' => '' })
    assert_equal({ '2026-PI4' => Date.new(2026, 10, 5) }, settings.pi_start_dates)
  end

  def test_pi_names_come_from_versions_and_start_dates
    project = Project.find(1)
    %w[2026-PI4-I1 2026-PI4-I2 2026-PI5-I1 Release-1].each { |name| Version.create!(project: project, name: name) }
    settings = PiBoardSettings.new('pi_start_dates' => { '2025-PI9' => '2025-01-06' })

    assert_equal %w[2025-PI9 2026-PI4 2026-PI5], settings.pi_names
  end

  def test_pi_start_dates_from_form_rows
    settings = PiBoardSettings.new('pi_start_dates' => { '0' => { 'pi' => '2026-PI4', 'date' => '2026-10-05' },
                                                         '1' => { 'pi' => '', 'date' => '2026-10-05' } })
    assert_equal({ '2026-PI4' => Date.new(2026, 10, 5) }, settings.pi_start_dates)
  end

  def test_match_iteration
    settings = PiBoardSettings.new(nil)

    assert_equal({ pi: '2026-PI4', number: 2 }, settings.match_iteration('2026-PI4-I2'))
    assert_nil settings.match_iteration('Release 1.0')
    assert_nil PiBoardSettings.new('iteration_pattern' => '(?<pi>').match_iteration('2026-PI4-I2')
  end

  def test_match_iteration_survives_a_timeout
    settings = PiBoardSettings.new(nil)
    settings.iteration_pattern.stubs(:match).raises(Regexp::TimeoutError)

    assert_nil settings.match_iteration('2026-PI4-I2')
    assert_empty settings.pi_names
  end

  def test_team_source
    assert_equal 'custom_field', PiBoardSettings.new(nil).team_source
    assert_equal 'subprojects', PiBoardSettings.new('team_source' => 'subprojects').team_source
    assert_equal 'custom_field', PiBoardSettings.new('team_source' => 'groups').team_source
  end

  def test_team_field_must_be_a_list_field
    list = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    string = IssueCustomField.create!(name: 'Squad', field_format: 'string')

    assert_equal list, PiBoardSettings.new('team_field_id' => list.id.to_s).team_field
    assert_nil PiBoardSettings.new('team_field_id' => string.id.to_s).team_field
  end

  def test_person_team_field_must_be_a_single_value_user_list_field
    single = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    multiple = UserCustomField.create!(name: 'Teams', field_format: 'list', possible_values: %w[Red Blue], multiple: true)
    string = UserCustomField.create!(name: 'Squad', field_format: 'string')
    issue_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])

    assert_equal single, PiBoardSettings.new('person_team_field_id' => single.id.to_s).person_team_field
    [multiple, string, issue_field].each do |field|
      assert_nil PiBoardSettings.new('person_team_field_id' => field.id.to_s).person_team_field
    end
    assert_nil PiBoardSettings.new(nil).person_team_field
  end

  def test_unmatched_person_teams_with_a_team_field
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red blue Green])
    values = { 'team_field_id' => team_field.id.to_s, 'person_team_field_id' => person_field.id.to_s }

    assert_equal %w[blue Green], PiBoardSettings.new(values).unmatched_person_teams
    assert_empty PiBoardSettings.new(values.except('person_team_field_id')).unmatched_person_teams
  end

  def test_unmatched_person_teams_with_subprojects_as_teams
    Project.find(4).update_column(:status, Project::STATUS_ARCHIVED)
    EnabledModule.create!(project_id: 1, name: 'program_board')
    person_field = UserCustomField.create!(
      name: 'Team', field_format: 'list',
      possible_values: ['eCookbook Subproject 1', 'eCookbook Subproject 2', 'OnlineStore']
    )
    settings = PiBoardSettings.new('team_source' => 'subprojects', 'person_team_field_id' => person_field.id.to_s)

    assert_equal ['eCookbook Subproject 2', 'OnlineStore'], settings.unmatched_person_teams
  end

  # The page lists the problems in the order an administrator solves them: trackers, pattern, team, PI, iteration.
  def test_the_configuration_errors_come_in_a_fixed_order
    settings = PiBoardSettings.new('iteration_source' => 'custom_field', 'iteration_pattern' => '(?<pi>')

    assert_equal [:text_pi_board_trackers_missing, :text_pi_board_iteration_pattern_invalid, :text_pi_board_team_field_missing,
                  :text_pi_board_pi_field_missing, :text_pi_board_iteration_field_missing], settings.configuration_errors
  end

  def test_team_field_required_only_for_custom_field_source
    assert_includes PiBoardSettings.new(nil).configuration_errors, :text_pi_board_team_field_missing
    assert_not_includes PiBoardSettings.new('team_source' => 'subprojects').configuration_errors,
                        :text_pi_board_team_field_missing
  end

  def test_team_field_must_be_enabled_for_all_task_trackers
    field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     trackers: [Tracker.find(1)])
    values = { 'tracker_roles' => { '1' => 'task', '3' => 'task' }, 'team_field_id' => field.id.to_s }

    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_team_field_trackers

    field.update!(trackers: Tracker.where(id: [1, 3]))
    assert_not_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_team_field_trackers
  end

  def test_complete_configuration
    field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     trackers: [Tracker.find(1)])
    pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', trackers: [Tracker.find(2)])
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature' },
                                   'team_field_id' => field.id.to_s, 'pi_field_id' => pi_field.id.to_s)
    assert_empty settings.configuration_errors
  end

  def test_pi_field_must_be_text_or_list
    string = IssueCustomField.create!(name: 'PI', field_format: 'string')
    list = IssueCustomField.create!(name: 'PI list', field_format: 'list', possible_values: %w[2026-PI4])
    date = IssueCustomField.create!(name: 'PI date', field_format: 'date')

    assert_equal string, PiBoardSettings.new('pi_field_id' => string.id.to_s).pi_field
    assert_equal list, PiBoardSettings.new('pi_field_id' => list.id.to_s).pi_field
    assert_nil PiBoardSettings.new('pi_field_id' => date.id.to_s).pi_field
    assert_includes PiBoardSettings.new(nil).configuration_errors, :text_pi_board_pi_field_missing
  end

  def test_remaining_estimate_field_must_be_numeric_and_is_optional
    float = IssueCustomField.create!(name: 'Remaining', field_format: 'float')
    int = IssueCustomField.create!(name: 'Remaining h', field_format: 'int')
    string = IssueCustomField.create!(name: 'Remaining text', field_format: 'string')

    assert_equal float, PiBoardSettings.new('remaining_estimate_field_id' => float.id.to_s).remaining_estimate_field
    assert_equal int, PiBoardSettings.new('remaining_estimate_field_id' => int.id.to_s).remaining_estimate_field
    assert_nil PiBoardSettings.new('remaining_estimate_field_id' => string.id.to_s).remaining_estimate_field
    assert_empty PiBoardSettings.new(nil).configuration_errors.grep(/remaining/)
  end

  def test_feature_estimate_field_must_be_numeric_and_is_optional
    float = IssueCustomField.create!(name: 'Feature days', field_format: 'float')
    int = IssueCustomField.create!(name: 'Feature days int', field_format: 'int')
    string = IssueCustomField.create!(name: 'Feature days text', field_format: 'string')

    assert_equal float, PiBoardSettings.new('feature_estimate_field_id' => float.id.to_s).feature_estimate_field
    assert_equal int, PiBoardSettings.new('feature_estimate_field_id' => int.id.to_s).feature_estimate_field
    assert_nil PiBoardSettings.new('feature_estimate_field_id' => string.id.to_s).feature_estimate_field
    assert_empty PiBoardSettings.new(nil).configuration_errors.grep(/feature_estimate/)
  end

  def test_feature_estimate_field_must_be_enabled_for_all_feature_trackers
    field = IssueCustomField.create!(name: 'Feature days', field_format: 'float', trackers: [Tracker.find(2)])
    values = { 'tracker_roles' => { '2' => 'feature', '3' => 'feature' }, 'feature_estimate_field_id' => field.id.to_s }

    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_feature_estimate_field_trackers
    field.update!(trackers: Tracker.where(id: [2, 3]))
    assert_not_includes PiBoardSettings.new(values).configuration_errors,
                        :text_pi_board_feature_estimate_field_trackers
  end

  def test_pi_field_must_be_enabled_for_all_feature_trackers
    field = IssueCustomField.create!(name: 'PI', field_format: 'string', trackers: [Tracker.find(1)])
    values = { 'tracker_roles' => { '2' => 'feature' }, 'pi_field_id' => field.id.to_s }

    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_pi_field_trackers
    field.update!(trackers: [Tracker.find(2)])
    assert_not_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_pi_field_trackers
  end

  def test_remaining_estimate_may_be_redmines_estimated_remaining_time
    settings = PiBoardSettings.new('remaining_estimate_field_id' => 'estimated_remaining_hours')
    assert settings.remaining_estimate_builtin?
    assert_nil settings.remaining_estimate_field
    assert_empty settings.configuration_errors.grep(/remaining/)
    assert_not PiBoardSettings.new(nil).remaining_estimate_builtin?
  end

  def test_remaining_estimate_field_must_be_enabled_for_all_task_trackers
    field = IssueCustomField.create!(name: 'Remaining', field_format: 'float', trackers: [Tracker.find(1)])
    values = { 'tracker_roles' => { '1' => 'task', '3' => 'task' }, 'remaining_estimate_field_id' => field.id.to_s }

    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_remaining_estimate_field_trackers
    field.update!(trackers: Tracker.where(id: [1, 3]))
    assert_not_includes PiBoardSettings.new(values).configuration_errors,
                        :text_pi_board_remaining_estimate_field_trackers
  end

  def test_iteration_calendar
    assert_equal 'versions', PiBoardSettings.new(nil).iteration_calendar
    assert_equal 'plugin', PiBoardSettings.new('iteration_calendar' => 'plugin').iteration_calendar
    assert_equal 'versions', PiBoardSettings.new('iteration_calendar' => 'sprints').iteration_calendar
  end

  # Without versions as iterations, a task can keep its iteration only in custom fields.
  def test_the_calendar_in_the_plugin_needs_iterations_in_custom_fields
    values = { 'tracker_roles' => { '1' => 'task' }, 'iteration_calendar' => 'plugin' }
    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_iteration_calendar_needs_fields
    assert_not_includes PiBoardSettings.new(values.merge('iteration_source' => 'custom_field')).configuration_errors,
                        :text_pi_board_iteration_calendar_needs_fields
  end

  # The plugin's calendar names its iterations itself and never reads the pattern.
  def test_an_invalid_iteration_pattern_does_not_matter_with_the_calendar_in_the_plugin
    values = { 'iteration_pattern' => '(?<pi>', 'iteration_calendar' => 'plugin' }
    assert_not_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_iteration_pattern_invalid
  end

  def test_iteration_source
    assert_equal 'versions', PiBoardSettings.new(nil).iteration_source
    assert_equal 'custom_field', PiBoardSettings.new('iteration_source' => 'custom_field').iteration_source
    assert_equal 'versions', PiBoardSettings.new('iteration_source' => 'sprints').iteration_source
  end

  def test_task_trackers_need_the_target_version_with_versions_as_iterations
    tracker = Tracker.find(3)
    tracker.update!(core_fields: tracker.core_fields - ['fixed_version_id'])
    values = { 'tracker_roles' => { '1' => 'task', '3' => 'task' } }

    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_task_tracker_version_disabled
    assert_not_includes PiBoardSettings.new(values.merge('iteration_source' => 'custom_field')).configuration_errors,
                        :text_pi_board_task_tracker_version_disabled
  end

  def test_iteration_field_with_custom_field_source
    values = { 'tracker_roles' => { '1' => 'task' }, 'iteration_source' => 'custom_field' }
    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_iteration_field_missing

    field = IssueCustomField.create!(name: 'Iteration', field_format: 'list', possible_values: %w[1 2],
                                     trackers: [Tracker.find(2)])
    values['iteration_field_id'] = field.id.to_s
    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_iteration_field_trackers

    field.update!(trackers: [Tracker.find(1)])
    assert_empty PiBoardSettings.new(values).configuration_errors.grep(/iteration_field/)
  end

  def test_pi_fields_also_on_task_trackers_with_custom_field_source
    pi_field = IssueCustomField.create!(name: 'PI', field_format: 'list', possible_values: %w[4 5],
                                        trackers: [Tracker.find(2)])
    year = IssueCustomField.create!(name: 'PI Year', field_format: 'list', possible_values: %w[2026],
                                    trackers: [Tracker.find(2)])
    values = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' }, 'pi_field_id' => pi_field.id.to_s,
               'pi_year_field_id' => year.id.to_s }

    assert_empty PiBoardSettings.new(values).configuration_errors.grep(/pi_(year_)?field_trackers/)
    errors = PiBoardSettings.new(values.merge('iteration_source' => 'custom_field')).configuration_errors
    assert_includes errors, :text_pi_board_pi_field_trackers
    assert_includes errors, :text_pi_board_pi_year_field_trackers
  end

  def test_hours_per_day
    assert_equal 8.0, PiBoardSettings.new(nil).hours_per_day
    assert_equal 1.0, PiBoardSettings.new('hours_per_day' => '1').hours_per_day
    assert_equal 8.4, PiBoardSettings.new('hours_per_day' => '8.4').hours_per_day
    %w[0 -2 abc Infinity].each do |value|
      assert_equal 8.0, PiBoardSettings.new('hours_per_day' => value).hours_per_day, value
    end
  end

  def test_overlap_field_must_be_boolean_and_is_optional
    bool = IssueCustomField.create!(name: 'May overlap', field_format: 'bool', trackers: [Tracker.find(1)])
    text = IssueCustomField.create!(name: 'Overlap', field_format: 'string')
    values = { 'tracker_roles' => { '1' => 'task', '3' => 'task' }, 'overlap_field_id' => bool.id.to_s }

    assert_equal bool, PiBoardSettings.new(values).overlap_field
    assert_nil PiBoardSettings.new('overlap_field_id' => text.id.to_s).overlap_field
    assert_nil PiBoardSettings.new(nil).overlap_field
    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_overlap_field_trackers

    bool.update!(trackers: Tracker.where(id: [1, 3]))
    assert_not_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_overlap_field_trackers
  end

  def test_feature_priority_field_must_be_a_list_or_integer_field_and_is_optional
    list = IssueCustomField.create!(name: 'Feature priority', field_format: 'list', possible_values: %w[Must Could])
    int = IssueCustomField.create!(name: 'Priority number', field_format: 'int')
    text = IssueCustomField.create!(name: 'Priority text', field_format: 'string')

    assert_equal list, PiBoardSettings.new('feature_priority_field_id' => list.id.to_s).feature_priority_field
    assert_equal int, PiBoardSettings.new('feature_priority_field_id' => int.id.to_s).feature_priority_field
    assert_nil PiBoardSettings.new('feature_priority_field_id' => text.id.to_s).feature_priority_field
    assert_nil PiBoardSettings.new(nil).feature_priority_field
  end

  def test_rank_field_must_be_a_float_field_and_is_optional
    rank = IssueCustomField.create!(name: 'Rank', field_format: 'float', trackers: [Tracker.find(1)])
    int = IssueCustomField.create!(name: 'Order', field_format: 'int')
    values = { 'tracker_roles' => { '1' => 'task', '3' => 'task' }, 'rank_field_id' => rank.id.to_s }

    assert_equal rank, PiBoardSettings.new(values).rank_field
    assert_nil PiBoardSettings.new('rank_field_id' => int.id.to_s).rank_field
    assert_includes PiBoardSettings.new(values).configuration_errors, :text_pi_board_rank_field_trackers
  end

  def test_dependency_relation_type
    assert_equal 'precedes', PiBoardSettings.new(nil).dependency_relation_type
    assert_equal 'blocks', PiBoardSettings.new('dependency_relation_type' => 'blocks').dependency_relation_type
    assert_equal 'precedes', PiBoardSettings.new('dependency_relation_type' => 'duplicates').dependency_relation_type
  end

  def test_refresh_interval
    assert_equal 30, PiBoardSettings.new(nil).refresh_interval
    assert_equal 15, PiBoardSettings.new('refresh_interval' => '15').refresh_interval
    assert_equal 2, PiBoardSettings.new('refresh_interval' => '1').refresh_interval
    assert_equal 0, PiBoardSettings.new('refresh_interval' => '0').refresh_interval
    assert_equal 30, PiBoardSettings.new('refresh_interval' => 'often').refresh_interval
    assert_equal 10, PiBoardSettings.new('refresh_interval' => '010').refresh_interval, 'decimal, not octal'
    assert_equal 8, PiBoardSettings.new('refresh_interval' => '08').refresh_interval
  end

  def test_carry_over_moves_the_task_unless_a_follow_up_is_chosen
    assert_equal 'move', PiBoardSettings.new(nil).carry_over_mode
    assert_equal 'follow_up', PiBoardSettings.new('carry_over_mode' => 'follow_up').carry_over_mode
    assert_equal 'move', PiBoardSettings.new('carry_over_mode' => 'copy').carry_over_mode
  end

  def test_the_status_of_a_task_with_a_follow_up_is_a_closed_one
    closed = IssueStatus.where(is_closed: true).last
    open = IssueStatus.where(is_closed: false).first

    assert_equal closed, PiBoardSettings.new('carry_over_close_status_id' => closed.id.to_s).carry_over_close_status
    assert_nil PiBoardSettings.new('carry_over_close_status_id' => open.id.to_s).carry_over_close_status
    assert_nil PiBoardSettings.new(nil).carry_over_close_status
  end

  def errors(board, field)
    PiBoardSettings.new(board.settings.merge('rank_field_id' => field.id.to_s)).configuration_errors
  end

  def test_rank_field_must_be_enabled_for_the_feature_trackers_too
    with_backlog_board(rank: false) do |board|
      field = IssueCustomField.create!(name: 'Rank 2', field_format: 'float', is_for_all: true, tracker_ids: [1])

      assert_includes errors(board, field), :text_pi_board_rank_field_trackers
      field.update!(tracker_ids: [1, 2])
      assert_not_includes errors(board, field), :text_pi_board_rank_field_trackers
    end
  end
end
