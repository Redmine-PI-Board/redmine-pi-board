require_relative '../test_helper'

class PiBoardSettingsTest < ActiveSupport::TestCase
  def test_tracker_roles
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'task', '4' => '' })

    assert_equal [2], settings.feature_tracker_ids
    assert_equal [1, 3], settings.task_tracker_ids.sort
    assert settings.configured?
  end

  def test_unknown_roles_are_ignored
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'epic' })
    assert_empty settings.tracker_roles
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
end
