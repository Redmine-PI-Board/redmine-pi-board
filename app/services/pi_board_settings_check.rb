# frozen_string_literal: true

# The check of the plugin settings (PiBoardSettings#configuration_errors): what
# keeps the board from working, whatever the project. It asks the settings
# only through their public readers.
class PiBoardSettingsCheck
  def initialize(settings)
    @settings = settings
  end

  # Locale keys of the problems; empty when the configuration is complete.
  def errors
    (general_errors + placement_errors + optional_field_errors).compact
  end

  private

  attr_reader :settings

  # The iteration pattern is read only by the versions calendar.
  def general_errors
    [
      (:text_pi_board_trackers_missing unless feature_tracker_ids.any? && task_tracker_ids.any?),
      (:text_pi_board_iteration_pattern_invalid unless settings.iteration_calendar == 'plugin' || settings.iteration_pattern)
    ]
  end

  # The fields that say where a card goes: its team (the row), its PI and its
  # iteration (the column).
  def placement_errors
    [
      (team_field_error if settings.team_source == 'custom_field'),
      field_error(settings.pi_field, pi_tracker_ids, :text_pi_board_pi_field_trackers,
                  missing: :text_pi_board_pi_field_missing),
      field_error(settings.pi_year_field, pi_tracker_ids, :text_pi_board_pi_year_field_trackers),
      iteration_error
    ]
  end

  def optional_field_errors
    [
      field_error(settings.remaining_estimate_field, task_tracker_ids, :text_pi_board_remaining_estimate_field_trackers),
      field_error(settings.feature_estimate_field, feature_tracker_ids, :text_pi_board_feature_estimate_field_trackers),
      field_error(settings.overlap_field, task_tracker_ids, :text_pi_board_overlap_field_trackers),
      # The rank also orders the PI-Features of the PI backlog.
      field_error(settings.rank_field, task_tracker_ids + feature_tracker_ids, :text_pi_board_rank_field_trackers)
    ]
  end

  def team_field_error
    field_error(settings.team_field, task_tracker_ids, :text_pi_board_team_field_trackers,
                missing: :text_pi_board_team_field_missing)
  end

  def iteration_error
    if settings.iteration_source == 'versions'
      return :text_pi_board_iteration_calendar_needs_fields if settings.iteration_calendar == 'plugin'

      :text_pi_board_task_tracker_version_disabled if version_disabled_for_tasks?
    else
      field_error(settings.iteration_field, task_tracker_ids, :text_pi_board_iteration_field_trackers,
                  missing: :text_pi_board_iteration_field_missing)
    end
  end

  # A tracker with the target version disabled could never be planned.
  def version_disabled_for_tasks?
    Tracker.where(id: task_tracker_ids).any? { |t| t.disabled_core_fields.include?('fixed_version_id') }
  end

  # The error of a field the board needs on issues of the given trackers:
  # missing if it is not set (nil for an optional field), not_for_trackers if
  # it is not enabled for all of them, or nil.
  def field_error(field, tracker_ids, not_for_trackers, missing: nil)
    return missing unless field

    not_for_trackers unless field_for_trackers?(field, tracker_ids)
  end

  # Redmine shows and saves a custom field only for the trackers it is enabled
  # for; elsewhere it reads as empty and changes are dropped.
  def field_for_trackers?(field, tracker_ids)
    (tracker_ids - field.tracker_ids).empty?
  end

  # The trackers whose issues carry a PI: the features, and with iterations in
  # custom fields also the tasks.
  def pi_tracker_ids
    settings.iteration_source == 'custom_field' ? feature_tracker_ids + task_tracker_ids : feature_tracker_ids
  end

  def feature_tracker_ids
    settings.feature_tracker_ids
  end

  def task_tracker_ids
    settings.task_tracker_ids
  end
end
