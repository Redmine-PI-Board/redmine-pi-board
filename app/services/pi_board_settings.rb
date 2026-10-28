# Typed access to the plugin settings (Administration → Plugins → Configure).
# Redmine stores them as one serialized hash with string values; everything else
# in the plugin reads them through this class.
class PiBoardSettings
  TRACKER_ROLES = %w[feature task].freeze

  # Recognizes version names such as "2026-PI4-I2": PI "2026-PI4", iteration 2.
  DEFAULT_ITERATION_PATTERN = '\A(?<pi>\d{4}-PI\d+)-I(?<iteration>\d+)\z'.freeze
  ITERATION_PATTERN_GROUPS = %w[pi iteration].freeze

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

  def iteration_pattern_source
    @values[:iteration_pattern].presence || DEFAULT_ITERATION_PATTERN
  end

  # The pattern as a Regexp, or nil if it is invalid or lacks a named group.
  # The timeout guards against patterns that backtrack catastrophically.
  def iteration_pattern
    return @iteration_pattern if defined?(@iteration_pattern)

    @iteration_pattern = begin
      pattern = Regexp.new(iteration_pattern_source, timeout: 1)
      pattern if (ITERATION_PATTERN_GROUPS - pattern.names).empty?
    rescue RegexpError
      nil
    end
  end

  # Optional date custom field on versions that holds an iteration's start date.
  def iteration_start_field
    id = @values[:iteration_start_field_id].presence
    id && VersionCustomField.find_by(id: id, field_format: 'date')
  end

  # Start dates of PIs entered by the administrator, by PI name.
  def pi_start_dates
    (@values[:pi_start_dates] || {}).to_h.filter_map do |pi, date|
      parsed = Date.iso8601(date.to_s) rescue nil
      [pi.to_s, parsed] if parsed
    end.to_h
  end

  # Names of all PIs found in version names, plus those that already have a
  # start date, so the administrator can enter a start date for each.
  def pi_names
    names = pi_start_dates.keys
    if iteration_pattern
      Version.distinct.pluck(:name).each do |name|
        match = iteration_pattern.match(name)
        names << match[:pi] if match
      end
    end
    names.uniq.sort
  end

  # Locale keys of the problems that keep the board from working; empty when
  # the configuration is complete.
  def configuration_errors
    errors = []
    errors << :text_pi_board_trackers_missing unless feature_tracker_ids.any? && task_tracker_ids.any?
    errors << :text_pi_board_iteration_pattern_invalid unless iteration_pattern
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
