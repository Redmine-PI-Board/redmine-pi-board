# frozen_string_literal: true

# Typed access to the plugin settings (Administration → Plugins → Configure).
# Redmine stores them as one serialized hash with string values; everything else
# in the plugin reads them through this class.
class PiBoardSettings
  TRACKER_ROLES = %w[feature task absence].freeze
  TEAM_SOURCES = %w[custom_field subprojects].freeze
  PI_FIELD_FORMATS = %w[string list].freeze
  NUMERIC_FIELD_FORMATS = %w[float int].freeze
  PRIORITY_FIELD_FORMATS = %w[list int].freeze
  PI_YEAR_FIELD_FORMATS = %w[string list int].freeze
  ITERATION_FIELD_FORMATS = %w[list int].freeze
  ITERATION_SOURCES = %w[versions custom_field].freeze
  DEFAULT_REFRESH_INTERVAL = 30
  MIN_REFRESH_INTERVAL = 2
  DEFAULT_HOURS_PER_DAY = 8.0
  DEPENDENCY_RELATION_TYPES = [IssueRelation::TYPE_PRECEDES, IssueRelation::TYPE_BLOCKS].freeze

  # Recognizes version names such as "2026-PI4-I2": PI "2026-PI4", iteration 2.
  DEFAULT_ITERATION_PATTERN = '\A(?<pi>\d{4}-PI\d+)-I(?<iteration>\d+)\z'
  ITERATION_PATTERN_GROUPS = %w[pi iteration].freeze

  # The settings of a project's board. Every project uses the plugin's settings
  # today; settings of a project's own would be found here, and the classes of a
  # board ask nowhere else.
  def self.for(_project)
    current
  end

  # The plugin's settings, for what belongs to the whole Redmine, such as the
  # live updates.
  def self.current
    new(Setting.plugin_redmine_pi_board)
  end

  def initialize(values)
    @values = (values || {}).to_h.with_indifferent_access
  end

  # The settings as they are stored, for a digest of what a board depends on.
  def to_h
    @values.to_h
  end

  # Each tracker has at most one role, so a tracker can never be, say, both a
  # feature and a task tracker, or an absence that also shows as a card.
  def tracker_roles
    (@values[:tracker_roles] || {}).to_h.select { |_id, role| TRACKER_ROLES.include?(role) }
  end

  def feature_tracker_ids
    tracker_ids_with_role('feature')
  end

  def task_tracker_ids
    tracker_ids_with_role('task')
  end

  # Issues of these trackers are absences of their assignee (see PiBoardAbsences).
  def absence_tracker_ids
    tracker_ids_with_role('absence')
  end

  # The project in which the board creates new absences. Absences themselves
  # count in whatever project they are.
  def absence_project
    return @absence_project if defined?(@absence_project)

    id = @values[:absence_project_id].presence
    @absence_project = id && Project.active.find_by(id: id)
  end

  # The tracker of new absences: the first absence tracker that is enabled in
  # the absence project, or nil if the board cannot create absences.
  def absence_tracker
    absence_project.trackers.where(id: absence_tracker_ids).sorted.first if absence_project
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
      parsed = begin
        Date.iso8601(date.to_s)
      rescue Date::Error
        nil
      end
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

  # The user custom field that holds a person's team: a list field with a
  # single value, so Redmine itself keeps a person in exactly one team.
  # Optional: without it the board has no lanes per person.
  def person_team_field
    custom_field(UserCustomField, :person_team_field_id, field_format: 'list', multiple: false)
  end

  # The names of all teams: the values of the team field, or with subprojects
  # as teams the active direct subprojects of every project with a board.
  def team_names
    if team_source == 'subprojects'
      Project.active.where(parent_id: Project.has_module(:program_board).select(:id)).distinct.pluck(:name)
    else
      team_field&.possible_values || []
    end
  end

  # The values of the person's team field that are no team. A person's team is
  # matched to the teams by name, so people with these values have no team.
  def unmatched_person_teams
    person_team_field ? person_team_field.possible_values - team_names : []
  end

  # The issue custom field that holds a feature's PI, e.g. "2026-PI4".
  def pi_field
    issue_field(:pi_field_id, PI_FIELD_FORMATS)
  end

  # Optional issue custom field with the year of a PI. With it, the PI field
  # holds only the PI's number and a PI is named "<year>-PI<number>", e.g.
  # "2026-PI4", as the versions of its iterations.
  def pi_year_field
    issue_field(:pi_year_field_id, PI_YEAR_FIELD_FORMATS)
  end

  # Where a task's iteration is stored: its target version (default), or the
  # iteration field together with the PI (and PI year) field. The iterations
  # themselves, with their dates, are the versions in both cases.
  def iteration_source
    ITERATION_SOURCES.include?(@values[:iteration_source]) ? @values[:iteration_source] : 'versions'
  end

  # The issue custom field that holds the number of a task's iteration in its
  # PI, e.g. 2 for "2026-PI4-I2". Only used with the custom field source.
  def iteration_field
    issue_field(:iteration_field_id, ITERATION_FIELD_FORMATS)
  end

  # The numeric issue custom field that holds a task's remaining estimate, in
  # the unit of Redmine's estimated time. Optional: only the spillover
  # functions need it.
  def remaining_estimate_field
    issue_field(:remaining_estimate_field_id, NUMERIC_FIELD_FORMATS)
  end

  # The numeric issue custom field that holds a PI-Feature's estimate, in days.
  # Optional: without it a feature's estimate is its estimated time.
  def feature_estimate_field
    issue_field(:feature_estimate_field_id, NUMERIC_FIELD_FORMATS)
  end

  # The boolean issue custom field that marks a task that may run on from its
  # iteration into the next. Optional: without it no task may overlap.
  def overlap_field
    issue_field(:overlap_field_id, 'bool')
  end

  # The list custom field of versions that says what kind of version it is, for
  # example a field "Type". Optional: without it the board shows no milestones.
  def release_type_field
    custom_field(VersionCustomField, :release_type_field_id, field_format: 'list')
  end

  # The values of that field that mark a release. Other values, such as a product increment, are
  # no milestones.
  def release_types
    return [] unless release_type_field

    Array(@values[:release_types]).map(&:to_s).reject(&:blank?) & release_type_field.possible_values
  end

  # The list or integer issue custom field that holds the priority of a
  # PI-Feature, for sorting and filtering the features panel. Optional: without
  # it the panel uses Redmine's issue priority.
  def feature_priority_field
    issue_field(:feature_priority_field_id, PRIORITY_FIELD_FORMATS)
  end

  # The float issue custom field that holds a card's rank within its cell.
  # Optional: without it the work is ordered by priority and issue number.
  def rank_field
    issue_field(:rank_field_id, 'float')
  end

  # The teams plan in days, Redmine keeps estimated time in hours: the hours
  # of one planning day. 1 if the teams type days into the estimated time.
  def hours_per_day
    hours = Float(@values[:hours_per_day].presence || DEFAULT_HOURS_PER_DAY, exception: false)
    hours&.finite? && hours.positive? ? hours : DEFAULT_HOURS_PER_DAY
  end

  # The Redmine relation type that is a dependency between tasks: "precedes"
  # (default; the other issue follows) or "blocks" (the other issue is blocked).
  def dependency_relation_type
    type = @values[:dependency_relation_type]
    DEPENDENCY_RELATION_TYPES.include?(type) ? type : IssueRelation::TYPE_PRECEDES
  end

  # Seconds between the board's checks for changes made by others; 0 turns
  # them off. Shorter intervals than MIN_REFRESH_INTERVAL are raised to it.
  def refresh_interval
    seconds = Integer(@values[:refresh_interval].presence || DEFAULT_REFRESH_INTERVAL, exception: false)
    return DEFAULT_REFRESH_INTERVAL if seconds.nil?

    seconds.positive? ? [seconds, MIN_REFRESH_INTERVAL].max : 0
  end

  # Whether the boards also get live updates over websockets. Off by
  # default: not every reverse proxy or application server passes websockets,
  # and polling (#refresh_interval) keeps running either way.
  def live_updates?
    @values[:live_updates] == '1'
  end

  # How "Carry over" takes a spillover to the next iteration: "move"
  # moves the task (default); "follow_up" creates a follow-up task there
  # and closes the original with #carry_over_close_status.
  CARRY_OVER_MODES = %w[move follow_up].freeze

  def carry_over_mode
    CARRY_OVER_MODES.include?(@values[:carry_over_mode]) ? @values[:carry_over_mode] : 'move'
  end

  # The closed status a task gets when it is carried over as a follow-up task.
  def carry_over_close_status
    IssueStatus.where(is_closed: true).find_by(id: @values[:carry_over_close_status_id])
  end

  # Whether the board turns on YJIT, Ruby's just-in-time compiler, in the Redmine
  # processes that show it (PiBoardYjit). Off by default: it is a setting
  # of the whole Ruby process, not of the plugin.
  def yjit?
    @values[:yjit] == '1'
  end

  # Public holidays: off until an administrator switches them on. The
  # list is one holiday per line (see PiBoardHolidays); blank means the Swiss ones.
  def holidays_enabled?
    @values[:holidays_enabled] == '1'
  end

  def holidays_text
    @values[:holidays].presence || PiBoardHolidays::SWISS
  end

  def holidays
    @holidays ||= PiBoardHolidays.new(holidays_text, enabled: holidays_enabled?)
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
    elsif !field_for_trackers?(pi_field, pi_tracker_ids)
      errors << :text_pi_board_pi_field_trackers
    end
    errors << :text_pi_board_pi_year_field_trackers if pi_year_field && !field_for_trackers?(pi_year_field, pi_tracker_ids)
    errors.concat(iteration_errors)
    if remaining_estimate_field && !field_for_trackers?(remaining_estimate_field, task_tracker_ids)
      errors << :text_pi_board_remaining_estimate_field_trackers
    end
    if feature_estimate_field && !field_for_trackers?(feature_estimate_field, feature_tracker_ids)
      errors << :text_pi_board_feature_estimate_field_trackers
    end
    errors << :text_pi_board_overlap_field_trackers if overlap_field && !field_for_trackers?(overlap_field, task_tracker_ids)
    # The rank also orders the PI-Features of the PI backlog.
    if rank_field && !field_for_trackers?(rank_field, task_tracker_ids + feature_tracker_ids)
      errors << :text_pi_board_rank_field_trackers
    end
    errors
  end

  def configured?
    configuration_errors.empty?
  end

  private

  # The trackers whose issues carry a PI: the features, and with iterations in
  # custom fields also the tasks.
  def pi_tracker_ids
    iteration_source == 'custom_field' ? feature_tracker_ids + task_tracker_ids : feature_tracker_ids
  end

  def iteration_errors
    if iteration_source == 'versions'
      # A tracker with the target version disabled could never be planned.
      disabled = Tracker.where(id: task_tracker_ids).any? { |t| t.disabled_core_fields.include?('fixed_version_id') }
      disabled ? [:text_pi_board_task_tracker_version_disabled] : []
    elsif iteration_field.nil?
      [:text_pi_board_iteration_field_missing]
    elsif !field_for_trackers?(iteration_field, task_tracker_ids)
      [:text_pi_board_iteration_field_trackers]
    else
      []
    end
  end

  def issue_field(key, formats)
    custom_field(IssueCustomField, key, field_format: formats)
  end

  # The custom field a setting names, or nil if it is not set or the field does
  # not meet the conditions (any more). Memoized: the board asks for the same
  # fields many times per request.
  def custom_field(type, key, **conditions)
    @custom_fields ||= {}
    return @custom_fields[key] if @custom_fields.key?(key)

    id = @values[key].presence
    @custom_fields[key] = id && type.find_by(id: id, **conditions)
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
