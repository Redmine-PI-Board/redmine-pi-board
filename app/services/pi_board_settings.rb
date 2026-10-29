# Typed access to the plugin settings (Administration → Plugins → Configure).
# Redmine stores them as one serialized hash with string values; everything else
# in the plugin reads them through this class.
class PiBoardSettings
  TRACKER_ROLES = %w[feature task].freeze
  TEAM_SOURCES = %w[custom_field subprojects].freeze
  PI_FIELD_FORMATS = %w[string list].freeze
  NUMERIC_FIELD_FORMATS = %w[float int].freeze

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
  # The timeout guards against patterns that backtrack catastrophically; version
  # names are short, so a sane pattern needs far less.
  def iteration_pattern
    return @iteration_pattern if defined?(@iteration_pattern)

    @iteration_pattern = begin
      pattern = Regexp.new(iteration_pattern_source, timeout: 0.1)
      pattern if (ITERATION_PATTERN_GROUPS - pattern.names).empty?
    rescue RegexpError
      nil
    end
  end

  # The PI name and iteration number of a version name, or nil if the name is no
  # iteration (or the pattern is invalid or times out on it).
  def match_iteration(version_name)
    match = iteration_pattern&.match(version_name)
    { pi: match[:pi], number: match[:iteration].to_i } if match
  rescue Regexp::TimeoutError
    nil
  end

  # Optional date custom field on versions that holds an iteration's start date.
  def iteration_start_field
    id = @values[:iteration_start_field_id].presence
    id && VersionCustomField.find_by(id: id, field_format: 'date')
  end

  # Start dates of PIs entered by the administrator, by PI name. The settings
  # form submits them as rows { "pi" => name, "date" => date }, so PI names never
  # end up in parameter names; a plain { name => date } hash is read as well.
  def pi_start_dates
    (@values[:pi_start_dates] || {}).to_h.filter_map do |key, value|
      pi, date = value.respond_to?(:to_h) ? value.to_h.values_at('pi', 'date') : [key, value]
      parsed = Date.iso8601(date.to_s) rescue nil
      [pi.to_s, parsed] if pi.present? && parsed
    end.to_h
  end

  # Where the board's rows come from: values of a list custom field (default) or
  # the direct subprojects of the board's project.
  def team_source
    TEAM_SOURCES.include?(@values[:team_source]) ? @values[:team_source] : 'custom_field'
  end

  # The list-type issue custom field whose values are the teams.
  def team_field
    issue_field(:team_field_id, 'list')
  end

  # The issue custom field that holds a feature's PI, e.g. "2026-PI4".
  def pi_field
    issue_field(:pi_field_id, PI_FIELD_FORMATS)
  end

  # The numeric issue custom field that holds a task's remaining estimate in
  # hours. Optional: only the spillover functions need it.
  def remaining_estimate_field
    issue_field(:remaining_estimate_field_id, NUMERIC_FIELD_FORMATS)
  end

  # Names of all PIs found in version names, plus those that already have a
  # start date, so the administrator can enter a start date for each.
  def pi_names
    names = pi_start_dates.keys
    Version.distinct.pluck(:name).each do |name|
      match = match_iteration(name)
      names << match[:pi] if match
    end
    names.uniq.sort
  end

  # Locale keys of the problems that keep the board from working; empty when
  # the configuration is complete.
  def configuration_errors
    errors = []
    errors << :text_pi_board_trackers_missing unless feature_tracker_ids.any? && task_tracker_ids.any?
    errors << :text_pi_board_iteration_pattern_invalid unless iteration_pattern
    if team_source == 'custom_field'
      if team_field.nil?
        errors << :text_pi_board_team_field_missing
      elsif !field_for_trackers?(team_field, task_tracker_ids)
        errors << :text_pi_board_team_field_trackers
      end
    end
    if pi_field.nil?
      errors << :text_pi_board_pi_field_missing
    elsif !field_for_trackers?(pi_field, feature_tracker_ids)
      errors << :text_pi_board_pi_field_trackers
    end
    if remaining_estimate_field && !field_for_trackers?(remaining_estimate_field, task_tracker_ids)
      errors << :text_pi_board_remaining_estimate_field_trackers
    end
    errors
  end

  def configured?
    configuration_errors.empty?
  end

  private

  # Memoized: the board asks for the same fields many times per request.
  def issue_field(key, formats)
    @issue_fields ||= {}
    return @issue_fields[key] if @issue_fields.key?(key)

    id = @values[key].presence
    @issue_fields[key] = id && IssueCustomField.find_by(id: id, field_format: formats)
  end

  # Redmine shows and saves a custom field only for the trackers it is enabled
  # for; elsewhere it reads as empty and changes are dropped.
  def field_for_trackers?(field, tracker_ids)
    (tracker_ids - field.tracker_ids).empty?
  end

  def tracker_ids_with_role(role)
    tracker_roles.select { |_id, r| r == role }.keys.map(&:to_i)
  end
end
