# frozen_string_literal: true

# Board context: what a program board consists of for a project. The board
# reads its PIs, iterations and trackers from here and needs to know nothing
# about how they are mapped to Redmine. Everything is derived from Redmine data
# and the plugin settings; nothing is stored.
class PiBoardContext
  Pi = Data.define(:name, :iterations) do
    def start_date = iterations.first&.start_date
    def end_date = iterations.last&.end_date
  end

  # version is the live Version record, not a copy: its status and dates are
  # current as of loading the context.
  Iteration = Data.define(:version, :pi_name, :number, :start_date, :end_date) do
    def id = version.id
    def name = version.name

    # Redmine assigns issues only to open versions, so cards cannot be moved
    # into locked or closed iterations.
    def locked? = !version.open?

    # The days of the iteration, or nil while a date is missing.
    def dates = (start_date..end_date if start_date && end_date)
  end

  # A row of the board. For a custom field team, field_value is the field's value;
  # for a subproject team, project is the subproject.
  Team = Data.define(:id, :name, :project, :field_value)

  # A PI's name with a PI year field: "<year>-PI<number>".
  PI_NAME = /\A(?<year>.+)-PI(?<number>[^-]+)\z/

  attr_reader :project, :settings

  def initialize(project, settings: PiBoardSettings.current)
    @project = project
    @settings = settings
  end

  # Looks up the iteration, PI, team and load of each issue only once while the
  # block runs (PB-908): building the data of a large board asks for them many
  # times per card. Only for reading: nothing may change an issue inside the
  # block, or the answers would be stale.
  def memoizing
    return yield if @memo

    begin
      @memo = Hash.new { |memo, name| memo[name] = {} }
      yield
    ensure
      @memo = nil
    end
  end

  # Locale keys of the problems that keep the board from working in this
  # project: the global ones of the settings plus those of the project tree.
  def configuration_errors
    @configuration_errors ||= find_configuration_errors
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

  # The PIs whose iterations are available to the project (its own and shared
  # versions), earliest first.
  def pis
    @pis ||= build_pis
  end

  def pi(name)
    (@pis_by_name ||= pis.each_with_object({}) { |pi, by_name| by_name[pi.name] ||= pi })[name]
  end

  # The PI before another one, or nil for the first.
  def pi_before(pi)
    index = pis.index(pi)
    pis[index - 1] if index&.positive?
  end

  # The PI that contains the day, otherwise the next one. PIs are ordered by
  # end date, so that is the first one that has not ended yet.
  def current_pi(today = User.current.today)
    pis.find { |pi| pi.end_date && pi.end_date >= today }
  end

  # The rows of the board, sorted by name. Tasks without a team belong to the
  # "No team" row, which is not part of this list (see #team_for).
  def teams
    @teams ||=
      if settings.team_source == 'subprojects'
        project.children.active.map { |child| Team.new(id: child.id.to_s, name: child.name, project: child, field_value: nil) }
      else
        (team_field&.possible_values || []).map { |value| Team.new(id: value, name: value, project: nil, field_value: value) }
      end.sort_by { |team| team.name.downcase }
  end

  # The team row an issue belongs to, or nil for "No team". For many issues,
  # preload what it reads: :project with subprojects as teams, :custom_values
  # with a team field.
  def team_for(issue)
    memo(:team_for, issue.id) do
      if settings.team_source == 'subprojects'
        teams.find { |team| issue.project.is_or_is_descendant_of?(team.project) }
      else
        value = custom_value(issue, team_field)
        teams.find { |team| team.field_value == value }
      end
    end
  end

  # The issue attributes that move an issue into a team row (nil: "No team"),
  # for the write path to apply as the acting user. Empty if the issue is
  # already in that row, so an issue is never moved between projects needlessly,
  # and nil if no team field is configured. Check #team_change_errors first.
  def team_attributes(issue, team)
    if settings.team_source == 'subprojects'
      team_for(issue) == team ? {} : { 'project_id' => team_project(team).id.to_s }
    elsif team_field
      team_for(issue) == team ? {} : { 'custom_field_values' => { team_field.id.to_s => team&.field_value.to_s } }
    end
  end

  # Locale keys of the reasons why moving the issue into the team row would
  # fail or lose data. With subprojects as teams the issue changes its project,
  # and Redmine then silently drops a project it may not move to, and resets the
  # tracker, target version or parent that the new project does not allow.
  def team_change_errors(issue, team, user = User.current)
    return [] if settings.team_source != 'subprojects' || team_for(issue) == team

    target = team_project(team)
    errors = []
    errors << :text_pi_board_move_not_allowed unless issue.allowed_target_projects(user).include?(target)
    errors << :text_pi_board_move_tracker unless target.trackers.include?(issue.tracker)
    if issue.fixed_version && !target.shared_versions.include?(issue.fixed_version)
      errors << :text_pi_board_move_version
    end
    if issue.parent && !Issue.new(project: target).valid_parent_project?(issue.parent)
      errors << :text_pi_board_move_parent
    end
    errors
  end

  # True when "Team of a person" is configured. Without it the board shows
  # teams as rows only and offers no lanes per person.
  def person_lanes?
    person_team_field.present?
  end

  # The people of a team (nil: "No team"): the active members of the board's
  # project and its subprojects whose team is that row, sorted by name as
  # Redmine sorts users. Only people the current user may see.
  def members(team)
    members_by_team.fetch(team, [])
  end

  # Everyone on the board: the people of all teams and those without a team.
  def people
    members_by_team.values.flatten
  end

  # The absences of the people on the board, as far as the current user may
  # see them.
  def absences
    @absences ||= PiBoardAbsences.new(self)
  end

  # The team row of a user, or nil for "No team": the user has no team, or one
  # that is no row of the board. A person's team is matched to the rows by
  # name. For many users, preload :custom_values.
  def team_of(user)
    memo(:team_of, user.id) do
      name = person_team_field && user.custom_value_for(person_team_field)&.value.presence
      name && teams.find { |team| team.name == name }
    end
  end

  # The PI an issue is planned for, or nil. With a PI year field, the name is
  # built from the year and the PI number, e.g. "2026-PI4".
  def pi_of(issue)
    memo(:pi_of, issue.id) do
      number = field_value(issue, pi_field)
      next number unless pi_year_field

      year = field_value(issue, pi_year_field)
      "#{year}-PI#{number}" if year && number
    end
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

  # The iteration a task is planned for, or nil: its target version, or with
  # iterations in custom fields its PI and iteration number.
  def iteration_of(task)
    memo(:iteration_of, task.id) do
      if settings.iteration_source == 'custom_field'
        number = field_value(task, iteration_field)
        number && iteration_by_number(pi_of(task), number.to_i)
      else
        iterations_by_id[task.fixed_version_id]
      end
    end
  end

  # The iteration that ended last before the day, or nil if none has ended.
  def last_ended_iteration(today = User.current.today)
    pis.flat_map(&:iterations).select { |iteration| iteration.end_date && iteration.end_date < today }
       .max_by(&:end_date)
  end

  # The iteration that follows another one, also across PIs, or nil.
  def iteration_after(iteration)
    @iterations_after ||= pis.flat_map(&:iterations).each_cons(2).to_h { |one, following| [one, following] }
    @iterations_after[iteration]
  end

  # The issue attributes that plan a task for an iteration (nil: "Unplanned",
  # which keeps the PI of a task with iterations in custom fields).
  def iteration_attributes(iteration)
    return { 'fixed_version_id' => iteration&.id.to_s } if settings.iteration_source != 'custom_field'

    attributes = { 'custom_field_values' => { iteration_field.id.to_s => iteration&.number.to_s } }
    iteration ? attributes.deep_merge(pi_attributes(iteration.pi_name) || {}) : attributes
  end

  # Efforts are in days everywhere on the board, the unit the teams plan in.
  # Redmine keeps them in the unit of its estimated time, and only the methods
  # below convert, with the setting "Hours per day".

  # A task's effort estimate in days, or nil: Redmine's estimated time.
  def estimate_of(task)
    to_days(task.estimated_hours)
  end

  # A PI-Feature's estimate in days, or nil: the value of the feature estimate
  # field, which is in days already and not converted (PB-108), or without
  # that field the feature's estimated time. Only read, never written.
  def feature_estimate_of(feature)
    field = settings.feature_estimate_field
    return estimate_of(feature) unless field

    Float(feature.custom_field_value(field), exception: false)
  end

  # The issue attributes that set a task's estimate in days (nil: none), for
  # the write path to apply as the acting user.
  def estimate_attributes(days)
    { 'estimated_hours' => days && (days * settings.hours_per_day).round(2) }
  end

  # A task's remaining estimate in days, or nil if not set or no field is
  # configured (see PiBoardSettings#remaining_estimate_field).
  def remaining_estimate_of(task)
    value = custom_value(task, remaining_estimate_field)
    to_days(Float(value)) if value.present?
  rescue ArgumentError, TypeError
    nil
  end

  # A card's rank within its cell, or nil if it has none or no rank field is
  # configured. Lower ranks come first.
  def rank_of(task)
    value = custom_value(task, settings.rank_field)
    Float(value, exception: false) if value.present?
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

  # Whether a task may run on from its iteration into the next one. It still
  # counts in the load of the iteration it is planned in.
  def may_overlap?(task)
    field = settings.overlap_field
    field.present? && custom_value(task, field) == '1'
  end

  # The days a task counts in the load of its cell, or nil without an
  # estimate: the remaining estimate of an unfinished task that has one,
  # otherwise the estimate.
  def load_of(task)
    memo(:load_of, task.id) { (remaining_estimate_of(task) unless task.closed?) || estimate_of(task) }
  end

  # Whether cards can be put in order (setting "Rank field").
  def rankable?
    settings.rank_field.present?
  end

  # The issue attributes that give an issue a rank, for the write path to apply
  # as the acting user; empty without a rank field.
  def rank_attributes(rank)
    return {} unless rankable?

    { 'custom_field_values' => { settings.rank_field.id.to_s => rank.to_s } }
  end

  # Loads the values of the board's own custom fields for many issues in one query,
  # without a record per value: building those records for every card took a large
  # part of loading a big board (PB-1003). Read through #custom_value.
  def preload_custom_values(issues)
    @preloaded_field_ids ||= [team_field, pi_field, pi_year_field, iteration_field, remaining_estimate_field,
                              settings.rank_field, settings.overlap_field].compact.map(&:id)
    @custom_values ||= {}
    ids = issues.map(&:id) - @custom_values.keys
    return if ids.empty?

    ids.each { |id| @custom_values[id] = {} }
    CustomValue.where(customized_type: 'Issue', customized_id: ids, custom_field_id: @preloaded_field_ids)
               .order(:id).pluck(:customized_id, :custom_field_id, :value)
               .each { |issue_id, field_id, value| (@custom_values[issue_id][field_id] ||= []) << value }
  end

  private

  def find_configuration_errors
    errors = settings.configuration_errors.dup
    if settings.team_source == 'custom_field' && team_field && !field_for_projects?(team_field)
      errors << :text_pi_board_team_field_projects
    end
    errors << :text_pi_board_pi_field_projects if pi_field && !field_for_projects?(pi_field)
    errors << :text_pi_board_pi_year_field_projects if pi_year_field && !field_for_projects?(pi_year_field)
    if settings.iteration_source == 'custom_field' && iteration_field && !field_for_projects?(iteration_field)
      errors << :text_pi_board_iteration_field_projects
    end
    if remaining_estimate_field && !field_for_projects?(remaining_estimate_field)
      errors << :text_pi_board_remaining_estimate_field_projects
    end
    if settings.feature_estimate_field && !field_for_projects?(settings.feature_estimate_field)
      errors << :text_pi_board_feature_estimate_field_projects
    end
    if settings.overlap_field && !field_for_projects?(settings.overlap_field)
      errors << :text_pi_board_overlap_field_projects
    end
    errors << :text_pi_board_rank_field_projects if settings.rank_field && !field_for_projects?(settings.rank_field)
    errors
  end

  def team_project(team)
    team ? team.project : project
  end

  def to_days(hours)
    hours && hours / settings.hours_per_day
  end

  def members_by_team
    @members_by_team ||= scope.members.sorted.preload(:custom_values).group_by { |user| team_of(user) }
  end

  def scope
    @scope ||= PiBoardScope.new(project, settings: settings)
  end

  # A custom field must be enabled in every project of the board's tree, or
  # issues there cannot carry a value.
  def field_for_projects?(field)
    field.is_for_all? || (scope.projects.ids - field.project_ids).empty?
  end

  def pi_field
    return @pi_field if defined?(@pi_field)

    @pi_field = settings.pi_field
  end

  def field_value(issue, field)
    custom_value(issue, field)&.presence
  end

  # The value of a custom field of an issue (the first one of a multiple field), or
  # nil. Redmine's custom_field_value builds the issue's whole list of field values
  # first, which for every card of a large board was the biggest part of building
  # the grid (PB-1003). Values preloaded for the board (#preload_custom_values) or
  # an issue loaded with its custom values are read directly; a new issue, or one
  # whose values were changed in memory, goes through Redmine as before.
  def custom_value(issue, field)
    return unless field
    if issue.new_record? || issue.instance_variable_get(:@custom_field_values)
      return Array(issue.custom_field_value(field)).first
    end

    preloaded = @custom_values&.dig(issue.id)
    return preloaded[field.id]&.first if preloaded && @preloaded_field_ids.include?(field.id)
    return Array(issue.custom_field_value(field)).first unless issue.association(:custom_values).loaded?

    issue.custom_values.find { |value| value.custom_field_id == field.id }&.value
  end

  # See #memoizing; outside it, or for an issue not saved yet, the block always runs.
  def memo(name, key)
    return yield unless @memo && key

    answers = @memo[name]
    answers.key?(key) ? answers[key] : (answers[key] = yield)
  end

  def iterations_by_id
    @iterations_by_id ||= pis.flat_map(&:iterations).index_by(&:id)
  end

  # The iteration with a number in a PI (iteration fields as the source); a board
  # looks this up several times for each card (PB-908).
  def iteration_by_number(pi_name, number)
    @iterations_by_number ||= pis.each_with_object({}) do |pi, by_number|
      pi.iterations.each { |iteration| by_number[[pi.name, iteration.number]] ||= iteration }
    end
    @iterations_by_number[[pi_name, number]]
  end

  def pi_year_field
    return @pi_year_field if defined?(@pi_year_field)

    @pi_year_field = settings.pi_year_field
  end

  def iteration_field
    return @iteration_field if defined?(@iteration_field)

    @iteration_field = settings.iteration_field
  end

  def remaining_estimate_field
    return @remaining_estimate_field if defined?(@remaining_estimate_field)

    @remaining_estimate_field = settings.remaining_estimate_field
  end

  def team_field
    return @team_field if defined?(@team_field)

    @team_field = settings.team_field
  end

  def person_team_field
    return @person_team_field if defined?(@person_team_field)

    @person_team_field = settings.person_team_field
  end

  def build_pis
    pis = iteration_versions.group_by { |entry| entry[:pi] }.map do |name, entries|
      Pi.new(name: name, iterations: build_iterations(name, entries.sort_by { |e| [e[:number], e[:version].id] }))
    end
    pis.sort_by { |pi| [pi.end_date&.jd || Float::INFINITY, pi.name] }
  end

  # Versions whose names are iterations. If several versions share a name (e.g.
  # one of the project and one shared system-wide), the project's own version
  # wins, then the oldest one, so each PI has every iteration number only once.
  def iteration_versions
    entries = project.shared_versions.filter_map do |version|
      match = settings.match_iteration(version.name)
      { version: version, pi: match[:pi], number: match[:number] } if match
    end
    entries.sort_by { |e| [e[:version].project_id == project.id ? 0 : 1, e[:version].id] }
           .uniq { |e| [e[:pi], e[:number]] }
  end

  # An iteration starts on its start date field, else the day after the previous
  # iteration ends; the first one of a PI starts with the PI. Lengths may differ.
  def build_iterations(pi_name, entries)
    previous_end = nil
    entries.each_with_index.map do |entry, index|
      version = entry[:version]
      start_date = start_date_field_value(version) ||
                   (index.zero? ? settings.pi_start_dates[pi_name] : previous_end&.+(1))
      previous_end = version.effective_date
      Iteration.new(version: version, pi_name: pi_name, number: entry[:number],
                    start_date: start_date, end_date: version.effective_date)
    end
  end

  def start_date_field_value(version)
    field = start_date_field
    value = field && version.custom_field_value(field)
    Date.iso8601(value) if value.present?
  rescue Date::Error
    nil
  end

  def start_date_field
    return @start_date_field if defined?(@start_date_field)

    @start_date_field = settings.iteration_start_field
  end
end
