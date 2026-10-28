require_relative '../test_helper'

# The plugin's section of Redmine's own plugin settings page.
class PiBoardSettingsControllerTest < Redmine::ControllerTest
  tests SettingsController
  fixtures :users, :email_addresses, :trackers, :projects, :versions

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
      assert_select "input[type=radio][name='settings[tracker_roles][#{tracker.id}]']", 3
    end
    assert_select 'input#pi_board_tracker_1_task[checked]'
    assert_select 'input#pi_board_tracker_2_none[checked]'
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
    assert_select 'input[type=date][name=?][value=?]', 'settings[pi_start_dates][2026-PI4]', '2026-10-05'
  end

  def test_invalid_iteration_pattern_is_flagged
    with_settings plugin_redmine_pi_board: { 'iteration_pattern' => '(?<pi>' } do
      get :plugin, params: { id: 'redmine_pi_board' }
    end
    assert_select '#pi-board-iterations .conflict'
  end
end
