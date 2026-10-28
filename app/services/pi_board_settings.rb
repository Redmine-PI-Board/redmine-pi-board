# Typed access to the plugin settings (Administration → Plugins → Configure).
# Redmine stores them as one serialized hash with string values; everything else
# in the plugin reads them through this class.
class PiBoardSettings
  TRACKER_ROLES = %w[feature task].freeze

  def self.current
    new(Setting.plugin_redmine_pi_board)
  end

  def initialize(values)
    @values = (values || {}).to_h.with_indifferent_access
  end

  # Each tracker has at most one role, so a tracker can never be both a feature
  # and a task tracker.
  def tracker_roles
    (@values[:tracker_roles] || {}).to_h.select { |_id, role| TRACKER_ROLES.include?(role) }
  end

  def feature_tracker_ids
    tracker_ids_with_role('feature')
  end

  def task_tracker_ids
    tracker_ids_with_role('task')
  end

  # Locale keys of the problems that keep the board from working; empty when
  # the configuration is complete.
  def configuration_errors
    errors = []
    errors << :text_pi_board_trackers_missing unless feature_tracker_ids.any? && task_tracker_ids.any?
    errors
  end

  def configured?
    configuration_errors.empty?
  end

  private

  def tracker_ids_with_role(role)
    tracker_roles.select { |_id, r| r == role }.keys.map(&:to_i)
  end
end
