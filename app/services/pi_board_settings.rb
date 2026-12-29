# frozen_string_literal: true

# Typed access to the plugin settings (Administration → Plugins → Configure).
# Redmine stores them as one serialized hash with string values; everything else
# in the plugin reads them through this class.
class PiBoardSettings
  TRACKER_ROLES = %w[feature task absence].freeze
  FEATURE_STATES = %w[planned completed].freeze
  TEAM_SOURCES = %w[custom_field subprojects].freeze
  # The formats of the custom fields the settings name; the settings form offers
  # only fields of these formats.
  LIST_FIELD_FORMATS = %w[list].freeze # team, team of a person, release type
  PI_FIELD_FORMATS = %w[string list].freeze
  NUMERIC_FIELD_FORMATS = %w[float int].freeze
  PRIORITY_FIELD_FORMATS = %w[list int].freeze
  PI_YEAR_FIELD_FORMATS = %w[string list int].freeze
  ITERATION_FIELD_FORMATS = %w[list int].freeze
  ITERATION_START_FIELD_FORMATS = %w[date].freeze
  OVERLAP_FIELD_FORMATS = %w[bool].freeze
  RANK_FIELD_FORMATS = %w[float].freeze
  # A person is in exactly one team, so their team field holds a single value.
  PERSON_TEAM_FIELD_CONDITIONS = { field_format: LIST_FIELD_FORMATS, multiple: false }.freeze
  ITERATION_SOURCES = %w[versions custom_field].freeze
  ITERATION_CALENDARS = %w[versions plugin].freeze
  CARRY_OVER_MODES = %w[move follow_up].freeze
  # For settings saved without a valid interval. A new installation starts with the one of init.rb.
  DEFAULT_REFRESH_INTERVAL = 30
  MIN_REFRESH_INTERVAL = 2
  DEFAULT_HOURS_PER_DAY = 8.0
  DEPENDENCY_RELATION_TYPES = [IssueRelation::TYPE_PRECEDES, IssueRelation::TYPE_BLOCKS].freeze
  # The value of the remaining estimate setting that chooses Redmine's own
  # estimated remaining time instead of a custom field: the issue attribute's
  # name, as Redmine names its own columns next to "cf_<id>" in queries.
  BUILTIN_REMAINING_ESTIMATE = 'estimated_remaining_hours'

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
  # live updates. Read past the query cache: Redmine keeps the settings per
  # process and reads one it has dropped from the database again. A request
  # that had read the settings before another one saved them would get the old
  # answer from its own query cache and put it back, where it stays until the
  # next save of any setting.
  def self.current
    new(Setting.uncached { Setting.plugin_redmine_pi_board })
  end

  def initialize(values)
    @values = (values || {}).to_h.with_indifferent_access
  end

  # The settings as they are stored, for a digest of what a board depends on.
  def to_h = @values.to_h

  # Each tracker has at most one role, so a tracker can never be, say, both a
  # feature and a task tracker, or an absence that also shows as a card.
  def tracker_roles = choices(@values[:tracker_roles], TRACKER_ROLES)

  def feature_tracker_ids = tracker_ids_with_role('feature')
  def task_tracker_ids = tracker_ids_with_role('task')

  # Issues of these trackers are absences of their assignee (see PiBoardAbsences).
  def absence_tracker_ids = tracker_ids_with_role('absence')

  # What the status of a PI-Feature says on the PI summary, "planned" or "completed", by the status id. Empty until the
  # administrator chooses statuses: PiBoardSummary then goes by what is closed.
  def feature_states = choices(@values[:feature_states], FEATURE_STATES)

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
    custom_field(VersionCustomField, :iteration_start_field_id, field_format: ITERATION_START_FIELD_FORMATS)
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
    issue_field(:team_field_id, LIST_FIELD_FORMATS)
  end

  # The user custom field that holds a person's team: a list field with a
  # single value, so Redmine itself keeps a person in exactly one team.
  # Optional: without it the board has no lanes per person.
  def person_team_field
    custom_field(UserCustomField, :person_team_field_id, **PERSON_TEAM_FIELD_CONDITIONS)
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
  # themselves, with their dates, come from the calendar (#iteration_calendar).
  def iteration_source
    ITERATION_SOURCES.include?(@values[:iteration_source]) ? @values[:iteration_source] : 'versions'
  end

  # Where the PIs and iterations and their dates come from: the versions whose
  # names match the iteration pattern (default), or the plugin's own calendar
  # (PiBoardIteration), which needs the iterations of tasks in custom fields.
  def iteration_calendar
    ITERATION_CALENDARS.include?(@values[:iteration_calendar]) ? @values[:iteration_calendar] : 'versions'
  end

  # The issue custom field that holds the number of a task's iteration in its
  # PI, e.g. 2 for "2026-PI4-I2". Only used with the custom field source.
  def iteration_field
    issue_field(:iteration_field_id, ITERATION_FIELD_FORMATS)
  end

  # The numeric issue custom field that holds a task's remaining estimate, in
  # the unit of Redmine's estimated time, or nil (none, or Redmine's estimated
  # remaining time). Optional: only the spillover functions need a remaining
  # estimate.
  def remaining_estimate_field
    issue_field(:remaining_estimate_field_id, NUMERIC_FIELD_FORMATS) unless remaining_estimate_builtin?
  end

  # Whether a task's remaining estimate is Redmine's estimated remaining time:
  # its estimated time less its % done.
  def remaining_estimate_builtin?
    @values[:remaining_estimate_field_id] == BUILTIN_REMAINING_ESTIMATE
  end

  # The numeric issue custom field that holds a PI-Feature's estimate, in days.
  # Optional: without it a feature's estimate is its estimated time.
  def feature_estimate_field
    issue_field(:feature_estimate_field_id, NUMERIC_FIELD_FORMATS)
  end

  # The boolean issue custom field that marks a task that may run on from its
  # iteration into the next. Optional: without it no task may overlap.
  def overlap_field
    issue_field(:overlap_field_id, OVERLAP_FIELD_FORMATS)
  end

  # The list custom field of versions that says what kind of version it is, for
  # example a field "Type". Optional: without it the board shows no milestones.
  def release_type_field
    custom_field(VersionCustomField, :release_type_field_id, field_format: LIST_FIELD_FORMATS)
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

  # The float issue custom field that holds the rank of a card within its cell
  # and of a PI-Feature in the PI backlog. Optional: without it the work is
  # ordered by priority and issue number.
  def rank_field
    issue_field(:rank_field_id, RANK_FIELD_FORMATS)
  end

  # The custom fields on issues that the board uses, by the name of their setting.
  def issue_fields
    { team_field: (team_field if team_source == 'custom_field'), pi_field: pi_field, pi_year_field: pi_year_field,
      iteration_field: (iteration_field if iteration_source == 'custom_field'), remaining_estimate_field: remaining_estimate_field,
      feature_estimate_field: feature_estimate_field, feature_priority_field: feature_priority_field,
      overlap_field: overlap_field, rank_field: rank_field }.compact
  end

  # The custom fields of the board, also those of versions and people, that Redmine does not show to everybody
  # (PiBoardFieldValues).
  def hidden_fields
    start_field = iteration_start_field if iteration_calendar == 'versions'
    { **issue_fields, iteration_start_field: start_field, release_type_field:, person_team_field: }.compact.reject { |_, field| field.visible? }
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
    # Base 10: a number field submits a leading zero as typed, which Integer reads as octal.
    seconds = Integer((@values[:refresh_interval].presence || DEFAULT_REFRESH_INTERVAL).to_s, 10, exception: false)
    return DEFAULT_REFRESH_INTERVAL if seconds.nil?

    seconds.positive? ? [seconds, MIN_REFRESH_INTERVAL].max : 0
  end

  # Whether the boards get live updates over websockets, in a new installation from the start (init.rb). Settings
  # that were saved before there was this one have them off. A board without an open websocket polls
  # (#refresh_interval).
  def live_updates?
    @values[:live_updates] == '1'
  end

  # How "Carry over" takes a spillover to the next iteration: "move"
  # moves the task (default); "follow_up" creates a follow-up task there
  # and closes the original with #carry_over_close_status.
  def carry_over_mode
    CARRY_OVER_MODES.include?(@values[:carry_over_mode]) ? @values[:carry_over_mode] : 'move'
  end

  # The closed status a task gets when it is carried over as a follow-up task.
  def carry_over_close_status
    IssueStatus.where(is_closed: true).find_by(id: @values[:carry_over_close_status_id])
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
  # the configuration is complete (PiBoardSettingsCheck).
  def configuration_errors = PiBoardSettingsCheck.new(self).errors

  private

  # The answers of a table of the settings form, by the id of the tracker or status, without the empty ones.
  def choices(table, allowed) = table.to_h.select { |_id, choice| allowed.include?(choice) }

  # The names of all teams: the values of the team field, or with subprojects
  # as teams the active direct subprojects of every project with a board.
  def team_names
    if team_source == 'subprojects'
      Project.active.where(parent_id: Project.has_module(:program_board).select(:id)).distinct.pluck(:name)
    else
      team_field&.possible_values || []
    end
  end

  def issue_field(key, formats)
    custom_field(IssueCustomField, key, field_format: formats)
  end

  # The custom field a setting names, or nil if it is not set or the field does
  # not meet the conditions (any more). All are read at once and kept: a request
  # asks for several of them, and for the same many times.
  def custom_field(type, key, field_format:, **conditions)
    field = custom_fields[@values[key].to_s]
    field if field.is_a?(type) && field_format.include?(field.field_format) && conditions.all? { |name, value| field[name] == value }
  end

  def custom_fields
    @custom_fields ||= begin
      fields = CustomField.where(id: @values.select { |name, _| name.end_with?('_field_id') }.values.compact_blank).to_a
      # PiBoardSettingsCheck asks each of them for its trackers.
      ActiveRecord::Associations::Preloader.new(records: fields.grep(IssueCustomField), associations: :trackers).call
      fields.index_by { |field| field.id.to_s }
    end
  end

  def tracker_ids_with_role(role)
    tracker_roles.select { |_id, r| r == role }.keys.map(&:to_i)
  end
end
