# frozen_string_literal: true

require_relative '../test_helper'

# The plugin's section of Redmine's own plugin settings page.
class PiBoardSettingsControllerTest < Redmine::ControllerTest
  tests SettingsController
  def setup
    @request.session[:user_id] = 1        # admin
  end

  def teardown
    Setting.clear_cache                   # the saved setting is rolled back with the test
  end

  def test_tracker_roles_form
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '1' => 'task' } } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_response :success
    Tracker.all.each do |tracker|
      assert_select "input[type=radio][name='settings[tracker_roles][#{tracker.id}]']", 4
    end
    assert_select 'input#pi_board_tracker_1_task[checked]'
    assert_select 'input#pi_board_tracker_2_none[checked]'
  end

  def test_the_statuses_of_the_pi_summary_are_chosen_in_a_table_and_saved
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select "#pi-board-feature-states input[type=radio][value=''][checked]", IssueStatus.count
    assert_select "input#pi_board_status_2_planned[aria-label='Assigned: Planned']"

    post :plugin, params: { id: 'redmine_pi_board', settings: { feature_states: { '1' => '', '2' => 'planned', '5' => 'completed', '6' => 'hidden' } } }
    assert_equal({ '2' => 'planned', '5' => 'completed', '6' => 'hidden' }, PiBoardSettings.current.feature_states)

    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'input#pi_board_status_2_planned[checked]'
    assert_select 'input#pi_board_status_5_completed[checked]'
    assert_select 'input#pi_board_status_6_hidden[checked]'
  end

  # Such a board works, but not everybody sees the same on it.
  def test_a_field_that_only_some_roles_see_is_named_with_what_the_others_miss
    team, pi = %w[Team PI].map { |name| IssueCustomField.create!(name: name, field_format: 'list', possible_values: %w[1 2], is_for_all: true) }
    with_settings(plugin_redmine_pi_board: { 'team_field_id' => team.id.to_s, 'pi_field_id' => pi.id.to_s }) do
      get :plugin, params: { id: 'redmine_pi_board' }
      assert_select '#pi-board-hidden-fields', 0

      team.update!(visible: false, roles: Role.where(id: [1, 2]))
      get :plugin, params: { id: 'redmine_pi_board' }
      assert_select '#pi-board-hidden-fields li', 1 do |(entry)|
        assert_equal 'Team (Team field), visible to Manager and Developer. ' \
                     'Everybody else sees every task under "No team" and cannot put a task into a team.', entry.text.squish
      end
    end
  end

  def test_a_field_of_versions_or_people_that_not_everybody_sees_is_named_too
    start = VersionCustomField.create!(name: 'Start', field_format: 'date', visible: false, roles: [Role.find(1)])
    team = UserCustomField.create!(name: 'Person team', field_format: 'list', possible_values: %w[1 2], visible: false)
    with_settings(plugin_redmine_pi_board: { 'iteration_start_field_id' => start.id.to_s, 'person_team_field_id' => team.id.to_s }) do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select '#pi-board-hidden-fields li', 2 do |entries|
      assert_match(/\AStart \(Iteration start date field\), visible to Manager\. For everybody else an iteration starts/, entries.first.text.squish)
      assert_match(/\APerson team \(Team of a person\), visible to administrators only\. Everybody else gets no People view/, entries.last.text.squish)
    end
  end

  # The public holidays are off at first and come with the Swiss ones; this year's dates are shown,
  # and a line that is no holiday is named.
  def test_the_public_holidays_section
    with_settings plugin_redmine_pi_board: { 'holidays' => "08-01 Swiss National Day\nno holiday" } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_response :success
    assert_select "input[type=checkbox]#settings_holidays_enabled[name='settings[holidays_enabled]']:not([checked])"
    assert_select 'textarea#settings_holidays', text: /08-01 Swiss National Day/
    assert_select '#pi-board-holidays-year', text: /Swiss National Day/
    assert_select '#pi-board-holidays-invalid li', text: 'no holiday'
  end

  # Only an administrator changes the holidays, for every project, and no issue changes with them.
  def test_an_administrator_adds_and_deletes_holidays_without_changing_an_issue
    issues = Issue.maximum(:updated_on)
    journals = Journal.count
    save = ->(holidays) { post :plugin, params: { id: 'redmine_pi_board', settings: { holidays_enabled: '1', holidays: holidays } } }

    save.call("2027-03-19 Founding Day\n08-01 Swiss National Day")
    assert_redirected_to '/settings/plugin/redmine_pi_board'
    assert PiBoardSettings.current.holidays.include?(Date.new(2027, 3, 19))
    assert_equal 'Founding Day', PiBoardSettings.current.holidays.in(Date.new(2027, 3, 19)..Date.new(2027, 3, 19)).sole.name

    save.call('08-01 Swiss National Day')
    assert_not PiBoardSettings.current.holidays.include?(Date.new(2027, 3, 19))
    assert PiBoardSettings.current.holidays.include?(Date.new(2027, 8, 1))
    assert_equal [issues, journals], [Issue.maximum(:updated_on), Journal.count]

    @request.session[:user_id] = 2
    save.call('')
    assert_response :forbidden
  end

  def test_a_blank_holiday_list_shows_the_swiss_holidays
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'textarea#settings_holidays', text: /easter\+39 Ascension Day/
    assert_select '#pi-board-holidays-invalid', 0
  end

  def test_the_carry_over_section_starts_on_moving_and_offers_the_closed_statuses
    get :plugin, params: { id: 'redmine_pi_board' }

    assert_select 'input#settings_carry_over_mode_move[name=?][checked]', 'settings[carry_over_mode]'
    assert_select 'input#settings_carry_over_mode_follow_up[name=?]:not([checked])', 'settings[carry_over_mode]'
    offered = css_select('select#settings_carry_over_close_status_id option').pluck('value').compact_blank
    assert_equal IssueStatus.where(is_closed: true).sorted.map { |status| status.id.to_s }, offered
  end

  def test_live_updates_over_websockets_are_a_setting_that_starts_on
    get :plugin, params: { id: 'redmine_pi_board' }

    assert_select 'label[for=settings_live_updates]', text: I18n.t(:field_pi_board_live_updates)
    assert_select "input[type=checkbox]#settings_live_updates[name='settings[live_updates]'][checked]"
    assert_select 'input#settings_refresh_interval[value=?]', '2'
  end

  def test_save_tracker_roles
    post :plugin, params: { id: 'redmine_pi_board',
                            settings: { tracker_roles: { '1' => 'task', '2' => 'feature', '3' => '' } } }
    assert_redirected_to '/settings/plugin/redmine_pi_board'

    settings = PiBoardSettings.current
    assert_equal [2], settings.feature_tracker_ids
    assert_equal [1], settings.task_tracker_ids
  end

  def test_iteration_settings_form
    Version.create!(project: Project.find(1), name: '2026-PI4-I1')
    field = VersionCustomField.create!(name: 'Start', field_format: 'date')
    with_settings plugin_redmine_pi_board: { 'pi_start_dates' => { '2026-PI4' => '2026-10-05' } } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_response :success
    assert_select 'input[name=?][value=?]', 'settings[iteration_pattern]', PiBoardSettings::DEFAULT_ITERATION_PATTERN
    assert_select 'select[name=?] option[value=?]', 'settings[iteration_start_field_id]', field.id.to_s
    assert_select 'input[type=hidden][name=?][value=?]', 'settings[pi_start_dates][0][pi]', '2026-PI4'
    assert_select 'input[type=date][name=?][value=?]', 'settings[pi_start_dates][0][date]', '2026-10-05'
  end

  def test_invalid_iteration_pattern_is_flagged
    with_settings plugin_redmine_pi_board: { 'iteration_pattern' => '(?<pi>' } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select '#pi-board-iterations .conflict'
  end

  def test_save_pi_start_dates_with_any_pi_name
    post :plugin, params: { id: 'redmine_pi_board',
                            settings: { pi_start_dates: { '0' => { pi: 'PI [7]', date: '2027-01-04' },
                                                          '1' => { pi: '2026-PI4', date: '' } } } }

    assert_equal({ 'PI [7]' => Date.new(2027, 1, 4) }, PiBoardSettings.current.pi_start_dates)
  end

  def test_settings_page_survives_a_pattern_that_times_out
    Version.create!(project: Project.find(1), name: '2026-PI4-I1')
    pattern = stub('pattern')
    pattern.stubs(:match).raises(Regexp::TimeoutError)
    PiBoardSettings.any_instance.stubs(:iteration_pattern).returns(pattern)
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_response :success
  end

  def test_team_settings_form
    field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    with_settings plugin_redmine_pi_board: { 'team_field_id' => field.id.to_s } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'input#settings_team_source_custom_field[checked]'
    assert_select 'input#settings_team_source_subprojects:not([checked])'
    assert_select 'select[name=?] option[selected][value=?]', 'settings[team_field_id]', field.id.to_s
  end

  def test_person_team_field_offers_single_value_user_list_fields
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    single = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    multiple = UserCustomField.create!(name: 'Teams', field_format: 'list', possible_values: %w[Red Blue], multiple: true)
    with_settings plugin_redmine_pi_board: { 'team_field_id' => team_field.id.to_s,
                                             'person_team_field_id' => single.id.to_s } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'select[name=?] option[selected][value=?]', 'settings[person_team_field_id]', single.id.to_s
    assert_select 'select[name=?] option[value=?]', 'settings[person_team_field_id]', multiple.id.to_s, count: 0
    assert_select 'select[name=?] option[value=?]', 'settings[person_team_field_id]', team_field.id.to_s, count: 0
    assert_select '#pi-board-unmatched-person-teams', count: 0
  end

  def test_person_teams_that_match_no_team_are_listed
    team_field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue])
    person_field = UserCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Green Yellow])
    with_settings plugin_redmine_pi_board: { 'team_field_id' => team_field.id.to_s,
                                             'person_team_field_id' => person_field.id.to_s } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select '#pi-board-unmatched-person-teams.warning', text: /Green and Yellow/
  end

  def test_absence_settings_form
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '3' => 'absence' }, 'absence_project_id' => '1' } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'input#pi_board_tracker_3_absence[checked]'
    assert_select 'select[name=?] option[selected][value=?]', 'settings[absence_project_id]', '1'
    assert_select '#pi-board-absence-tracker-not-in-project', 0
  end

  def test_absence_tracker_missing_in_the_absence_project_is_flagged
    Project.find(1).trackers.delete(Tracker.find(3))
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '3' => 'absence' }, 'absence_project_id' => '1' } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select '#pi-board-absence-tracker-not-in-project.warning'
  end

  def test_field_settings_form
    pi = IssueCustomField.create!(name: 'PI', field_format: 'string')
    remaining = IssueCustomField.create!(name: 'Remaining', field_format: 'float')
    with_settings plugin_redmine_pi_board: { 'pi_field_id' => pi.id.to_s } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'select[name=?] option[selected][value=?]', 'settings[pi_field_id]', pi.id.to_s
    assert_select 'select[name=?] option[value=?]', 'settings[remaining_estimate_field_id]', remaining.id.to_s
    assert_select 'select[name=?] option[value=?]', 'settings[remaining_estimate_field_id]', pi.id.to_s, count: 0
    assert_select 'input[type=number][name=?][value=?]', 'settings[hours_per_day]', '8'
    overlap = IssueCustomField.create!(name: 'May overlap', field_format: 'bool')
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'select[name=?] option', 'settings[overlap_field_id]', 2
    assert_select 'select[name=?] option[value=?]', 'settings[overlap_field_id]', overlap.id.to_s
    assert_select 'select[name=?] option[value=?]', 'settings[rank_field_id]', remaining.id.to_s
  end

  # The release type field is a list field of the versions; its values are offered as the release types.
  def test_the_release_type_field_offers_the_list_fields_of_versions_and_their_values
    type = VersionCustomField.create!(name: 'Type', field_format: 'list',
                                      possible_values: ['Feature release', 'Bugfix release', 'Product Increment'])
    text = VersionCustomField.create!(name: 'Notes', field_format: 'string')
    issue_list = IssueCustomField.create!(name: 'Kind', field_format: 'list', possible_values: %w[A B])
    get :plugin, params: { id: 'redmine_pi_board' }
    offered = css_select('select#settings_release_type_field_id option').pluck('value').compact_blank
    assert_includes offered, type.id.to_s
    assert_not_includes offered, text.id.to_s
    assert_not_includes offered, issue_list.id.to_s
    assert_select 'input[name=?]', 'settings[release_types][]', 0

    with_settings plugin_redmine_pi_board: { 'release_type_field_id' => type.id.to_s, 'release_types' => ['Feature release'] } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'select#settings_release_type_field_id option[selected][value=?]', type.id.to_s
    assert_select 'input[type=checkbox][name=?]', 'settings[release_types][]', 3
    assert_select 'input[type=checkbox][name=?][value=?][checked]', 'settings[release_types][]', 'Feature release'
    assert_select 'input[type=checkbox][name=?][value=?]:not([checked])', 'settings[release_types][]', 'Bugfix release'
  end

  # The empty choice of the feature priority field is Redmine's own issue priority, and it is the default.
  def test_feature_priority_field_offers_redmine_priority_first
    field = IssueCustomField.create!(name: 'Feature priority', field_format: 'list', possible_values: %w[Top Bottom])
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'select[name=?] option:first-child[value=""]', 'settings[feature_priority_field_id]',
                  text: 'Redmine priority (built-in)'
    assert_select 'select[name=?] option[value=?]', 'settings[feature_priority_field_id]', field.id.to_s
    assert_select 'select[name=?] option[selected]', 'settings[feature_priority_field_id]', 0
  end

  # The empty choice of the feature estimate field is Redmine's own estimated time, and it is the default.
  def test_feature_estimate_field_offers_redmine_estimated_time_first
    field = IssueCustomField.create!(name: 'Feature days', field_format: 'float')
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'select[name=?] option:first-child[value=""]', 'settings[feature_estimate_field_id]',
                  text: 'Redmine estimated time (built-in)'
    assert_select 'select[name=?] option[value=?]', 'settings[feature_estimate_field_id]', field.id.to_s
    assert_select 'select[name=?] option[selected]', 'settings[feature_estimate_field_id]', 0
  end

  # The remaining estimate is none by default; Redmine's estimated remaining time comes next, then the fields.
  def test_remaining_estimate_offers_none_and_redmines_estimated_remaining_time
    field = IssueCustomField.create!(name: 'Remaining', field_format: 'float')
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'select[name=?] option:nth-child(1)[value=""]', 'settings[remaining_estimate_field_id]', text: 'None'
    assert_select 'select[name=?] option:nth-child(2)[value=estimated_remaining_hours]', 'settings[remaining_estimate_field_id]',
                  text: 'Redmine estimated remaining time (built-in)'
    assert_select 'select[name=?] option[value=?]', 'settings[remaining_estimate_field_id]', field.id.to_s
    assert_select 'select[name=?] option[selected]', 'settings[remaining_estimate_field_id]', 0

    with_settings plugin_redmine_pi_board: { 'remaining_estimate_field_id' => 'estimated_remaining_hours' } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select 'select[name=?] option[selected][value=estimated_remaining_hours]', 'settings[remaining_estimate_field_id]'
  end

  # The calendar is the versions by default; the plugin's own calendar is one link away.
  def test_the_calendar_choice_links_to_the_plugins_calendar
    get :plugin, params: { id: 'redmine_pi_board' }
    assert_select 'input#settings_iteration_calendar_versions[checked]'
    assert_select 'input#settings_iteration_calendar_plugin:not([checked])'
    assert_select 'a#pi-board-calendar-link[href=?]', '/pi_board/iterations'
    assert_select 'label[for=settings_iteration_calendar_plugin]', text: 'In the plugin'

    post :plugin, params: { id: 'redmine_pi_board', settings: { iteration_calendar: 'plugin' } }
    assert_equal 'plugin', PiBoardSettings.current.iteration_calendar
  end

  def test_save_hours_per_day
    post :plugin, params: { id: 'redmine_pi_board', settings: { hours_per_day: '7.5' } }
    assert_equal 7.5, PiBoardSettings.current.hours_per_day
  end
end
