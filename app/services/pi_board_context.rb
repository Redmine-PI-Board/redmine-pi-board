# frozen_string_literal: true

# Board context: what a program board consists of for a project. The board
# reads its PIs, iterations, teams and trackers from here and needs to know
# nothing about how they are mapped to Redmine. Everything is derived from
# Redmine data and the plugin settings; nothing is stored. It is the facade of
# smaller classes: PiBoardCalendar (PIs and iterations), PiBoardTeams
# (team rows and people) and PiBoardFieldValues (custom field values); what a
# card's fields mean (PI, iteration, estimates, rank) stays here.
class PiBoardContext
  # A PI's name with a PI year field: "<year>-PI<number>".
  PI_NAME = /\A(?<year>.+)-PI(?<number>[^-]+)\z/

  attr_reader :project, :settings

  # The PIs and iterations (PiBoardCalendar) and the team rows and people
  # (PiBoardTeams) are kept by classes of their own; the context
  # stays the one interface the board reads them through.
  delegate :pis, :pi, :pi_before, :current_pi, :last_ended_iteration, :iteration_after, :iteration_position, to: :calendar
  delegate :teams, :team_for, :team_attributes, :team_change_errors, :row_project, :person_lanes?, :members, :people,
           :team_of, :known_teamless?, to: :team_rows
  delegate :shown?, to: :values
  # The settings memoize the fields they name.
  delegate :team_field, :pi_field, :pi_year_field, :iteration_field, :remaining_estimate_field,
           to: :settings, private: true

  def initialize(project, settings: PiBoardSettings.for(project))
    @project = project
    @settings = settings
  end

  # Loads the values of the board's own custom fields for many issues in one
  # query (PiBoardFieldValues).
  def preload_custom_values(issues)
    values.preload(issues)
  end

  # Locale keys of the problems that keep the board from working in this
  # project: the global ones of the settings plus those of the project tree.
  def configuration_errors
    @configuration_errors ||= settings.configuration_errors + project_field_errors
  end

  def configured?
    configuration_errors.empty?
  end

  def feature_trackers
    Tracker.where(id: settings.feature_tracker_ids).sorted
  end

  def task_trackers
    Tracker.where(id: settings.task_tracker_ids).sorted
  end

  # The absences of the people on the board, as far as the current user may
  # see them.
  def absences
    @absences ||= PiBoardAbsences.new(self)
  end

  # The PI an issue is planned for, or nil. With a PI year field, the name is
  # built from the year and the PI number, e.g. "2026-PI4".
  def pi_of(issue)
    number = values.present(issue, pi_field)
    return number unless pi_year_field

    year = values.present(issue, pi_year_field)
    "#{year}-PI#{number}" if year && number
  end

  # The issue attributes that plan an issue for a PI (nil: no PI), for the
  # write path to apply as the acting user; nil if no PI field is configured.
  def pi_attributes(pi_name)
    return unless pi_field
    return { 'custom_field_values' => { pi_field.id.to_s => pi_name.to_s } } unless pi_year_field

    match = PI_NAME.match(pi_name.to_s)
    { 'custom_field_values' => { pi_year_field.id.to_s => match&.[](:year).to_s,
                                 pi_field.id.to_s => match&.[](:number).to_s } }
  end

  # The issues that are planned as these attributes say (#pi_attributes, or #iteration_attributes with iterations in
  # custom fields).
  def planned_as(issues, attributes) = values.matching(issues, attributes['custom_field_values'])

  # The iteration a task is planned for, or nil: its target version, or with
  # iterations in custom fields its PI and iteration number.
  def iteration_of(task)
    return calendar.iteration_of_version(task.fixed_version_id) if iterations_in_versions?

    number = values.present(task, iteration_field)
    number && calendar.iteration_by_number(pi_of(task), number.to_i)
  end

  # Whether a task is planned through its target version; otherwise through
  # its PI and iteration fields.
  def iterations_in_versions?
    settings.iteration_source != 'custom_field'
  end

  # The issue attributes that plan a task for an iteration (nil: "Unplanned",
  # which keeps the PI of a task with iterations in custom fields).
  def iteration_attributes(iteration)
    return { 'fixed_version_id' => iteration&.id.to_s } if iterations_in_versions?

    attributes = { 'custom_field_values' => { iteration_field.id.to_s => iteration&.number.to_s } }
    iteration ? attributes.deep_merge(pi_attributes(iteration.pi_name) || {}) : attributes
  end

  # Efforts are in days everywhere on the board, the unit the teams plan in.
  # Redmine keeps them in the unit of its estimated time, and only the methods
  # below convert, with the setting "Hours per day" (and the issue form's script, pi_board_issue_estimates.js).

  # Hours of Redmine in days; nil without any.
  def to_days(hours)
    hours && hours / settings.hours_per_day
  end

  # A task's effort estimate in days, or nil: Redmine's estimated time.
  def estimate_of(task)
    to_days(task.estimated_hours)
  end

  # A PI-Feature's estimate in days, or nil: the value of the feature estimate
  # field, which is in days already and not converted, or without
  # that field the feature's estimated time.
  def feature_estimate_of(feature)
    field = settings.feature_estimate_field
    return estimate_of(feature) unless field

    Float(values.value(feature, field), exception: false)
  end

  # The issue attributes that set a task's estimate in days (nil: none), for
  # the write path to apply as the acting user.
  def estimate_attributes(days)
    { 'estimated_hours' => to_hours(days) }
  end

  # The issue attributes that set a task's remaining estimate in days (nil:
  # none), for the write path to apply as the acting user. Empty without a
  # remaining estimate field: Redmine's estimated remaining time follows the
  # % done and is not set. An integer field takes whole hours only, written
  # without decimals as Redmine expects: nil for days that are no whole hours.
  def remaining_estimate_attributes(days)
    return {} unless remaining_estimate_field

    hours = to_hours(days)
    if hours && remaining_estimate_field.field_format == 'int'
      return if hours != hours.round

      hours = hours.round
    end
    { 'custom_field_values' => { remaining_estimate_field.id.to_s => hours.to_s } }
  end

  # Whether tasks have a remaining estimate: Redmine's estimated remaining time
  # or a custom field (setting "Remaining estimate field").
  def remaining_estimate?
    settings.remaining_estimate_builtin? || remaining_estimate_field.present?
  end

  # Whether the board may change a remaining estimate: only one in a custom
  # field. Redmine computes its estimated remaining time from the % done.
  def remaining_estimate_editable?
    remaining_estimate_field.present?
  end

  # A task's remaining estimate in days, or nil if it has none or none is
  # configured (see #remaining_estimate?).
  def remaining_estimate_of(task)
    return builtin_remaining_estimate_of(task) if settings.remaining_estimate_builtin?

    to_days(Float(values.value(task, remaining_estimate_field), exception: false))
  end

  # A card's rank within its cell, or nil if it has none or no rank field is
  # configured. Lower ranks come first.
  def rank_of(task)
    Float(values.value(task, settings.rank_field), exception: false)
  end

  # Tasks in the order they are worked on: by rank; tasks without one follow,
  # ordered by priority, highest first, and then by issue number. For many
  # tasks, preload :priority.
  def in_work_order(tasks)
    tasks.sort_by { |task| work_order_key(task) }
  end

  # Where an issue goes in #in_work_order.
  def work_order_key(issue)
    [rank_of(issue) || Float::INFINITY, -(issue.priority&.position || 0), issue.id]
  end

  # The priority of a PI-Feature for the features panel: [name, key],
  # the highest priority with the smallest key. From the feature priority field
  # (a list: the first value is the highest; an integer: the smallest number), or
  # without it from Redmine's issue priority.
  def feature_priority_of(feature)
    field = settings.feature_priority_field
    return [feature.priority&.name, -(feature.priority&.position || 0)] unless field

    value = values.present(feature, field)
    return [nil, Float::INFINITY] unless value

    [value, field.field_format == 'list' ? (field.possible_values.index(value) || Float::INFINITY) : value.to_i]
  end

  # Whether a task may run on from its iteration into the next one. It still
  # counts in the load of the iteration it is planned in.
  def may_overlap?(task)
    field = settings.overlap_field
    field.present? && values.value(task, field) == '1'
  end

  # The days a task counts in the load of its cell, or nil without an
  # estimate: the remaining estimate of an unfinished task that has one,
  # otherwise the estimate.
  def load_of(task)
    (remaining_estimate_of(task) unless task.closed?) || estimate_of(task)
  end

  # Whether the user can put cards in order (setting "Rank field").
  def rankable?
    settings.rank_field.present? && values.shown?(settings.rank_field, project)
  end

  # The issue attributes that give an issue a rank, for the write path to apply
  # as the acting user; empty if the user cannot put cards in order.
  def rank_attributes(rank)
    return {} unless rankable?

    { 'custom_field_values' => { settings.rank_field.id.to_s => rank.to_s } }
  end

  private

  # The error of each field the board uses that is not enabled in every
  # project of the board's tree; a field that is not set has none.
  def project_field_errors
    {
      text_pi_board_team_field_projects: (team_field if settings.team_source == 'custom_field'),
      text_pi_board_pi_field_projects: pi_field,
      text_pi_board_pi_year_field_projects: pi_year_field,
      text_pi_board_iteration_field_projects: (iteration_field unless iterations_in_versions?),
      text_pi_board_remaining_estimate_field_projects: remaining_estimate_field,
      text_pi_board_feature_estimate_field_projects: settings.feature_estimate_field,
      text_pi_board_overlap_field_projects: settings.overlap_field,
      text_pi_board_rank_field_projects: settings.rank_field
    }.filter_map { |error, field| error if field && !field_for_projects?(field) }
  end

  # Redmine's estimated remaining time: the estimated time less the % done,
  # which Redmine takes from the status when % done is set by status. Nil
  # without an estimate, where Redmine answers 0.
  def builtin_remaining_estimate_of(task)
    to_days(task.estimated_remaining_hours) if task.estimated_hours
  end

  # Rounded only to drop the noise of floating point numbers: two decimals of an hour are too few
  # to give the days back as typed when a day has less than one hour.
  def to_hours(days)
    days && (days * settings.hours_per_day).round(6)
  end

  def scope
    @scope ||= PiBoardScope.new(project, settings: settings)
  end

  def calendar
    @calendar ||= PiBoardCalendar.new(project, settings, values: values)
  end

  def team_rows
    @team_rows ||= PiBoardTeams.new(project, settings, values: values, scope: scope)
  end

  def values
    @values ||= PiBoardFieldValues.new { settings.issue_fields.values }
  end

  # A custom field must be enabled in every project of the board's tree, or
  # issues there cannot carry a value.
  def field_for_projects?(field)
    field.is_for_all? || (scope.projects.ids - field.project_ids).empty?
  end
end
