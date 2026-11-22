# The cards of one PI on the board, grouped into cells by team row and
# iteration column. Everything is read from Redmine when the grid is built, so
# the board always shows the current state, including changes made outside it.
class PiBoardGrid
  # A lane of the people view (PB-208); principal nil is the "Unassigned" lane.
  Lane = Data.define(:principal, :team)
  LaneGroup = Data.define(:team, :lanes)

  attr_reader :context, :pi, :scope

  # only: an iteration of the PI to load the cards of, instead of the whole PI. A
  # move ranks the card among the cards of its new cell (PB-604), which needs that
  # one iteration only (PB-1003).
  def initialize(context, pi, scope, only: nil)
    @context = context
    @pi = pi
    @scope = scope
    @only = only
  end

  # The team rows; nil is the "No team" row, shown only when it has cards on the
  # iterations (tasks without an iteration are in the PI backlog).
  def teams
    @teams ||= context.teams + (cells.each_key.any? { |team_id, iteration_id| team_id.nil? && iteration_id } ? [nil] : [])
  end

  # The iteration columns in order; nil is the "Unplanned" column.
  def iterations
    pi.iterations + [nil]
  end

  # The iteration columns of the board. (#iterations also ends with nil, the
  # slot of the tasks without an iteration, which the PI backlog shows.)
  def columns
    pi.iterations
  end

  def cards(team, iteration)
    cells.fetch([team&.id, iteration&.id], [])
  end

  # The open tasks without an iteration, of all teams, in board order.
  def backlog_cards
    @backlog_cards ||= cells.select { |(_, iteration_id), _| iteration_id.nil? }
                            .values.flatten.then { |tasks| context.in_work_order(tasks) }
  end

  # Every card of the PI with its team row (nil: no team) and iteration (nil:
  # PI backlog).
  def placed_cards
    @placed_cards ||= cells.flat_map do |(team_id, iteration_id), cards|
      team = context.teams.find { |t| t.id == team_id }
      iteration = pi.iterations.find { |i| i.id == iteration_id }
      cards.map { |card| [card, team, iteration] }
    end
  end

  def all_cards
    placed_cards.map(&:first)
  end

  # PB-704: while the PI has not started, the open tasks still planned in the
  # iterations of the PI before it, in work order. They will probably spill
  # over, so the PI backlog lists them with the new work. They are no cards of
  # this PI: they count in no load and no finding until they are moved here.
  def expected_spillovers
    @expected_spillovers ||=
      if spillover_source
        tasks = PiBoardGrid.new(context, spillover_source, @scope).placed_cards
                           .filter_map { |task, _, iteration| task if iteration && !task.closed? }
        context.in_work_order(tasks)
      else
        []
      end
  end

  # The stamp of the tasks planned in the PI's iterations: changes whenever one
  # of them changes, is added or goes.
  def planned_stamp
    self.class.issues_stamp(planned_tasks)
  end

  # What changes whenever one of these issues changes (its lock version), one
  # joins or one leaves: a few aggregates the database computes, instead of the
  # number and lock version of every issue (PB-908; 2,250 cards are checked by
  # every open board at every refresh).
  def self.issues_stamp(issues)
    issues.pick(Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(issues.id), 0)'),
                Arel.sql('COALESCE(SUM(issues.lock_version), 0)'), Arel.sql('MAX(issues.updated_on)'))
  end

  # Load against capacity of the PI's cells, people and teams.
  def loads
    @loads ||= PiBoardLoads.new(context, cells.values.flatten, capacities)
  end

  # The dependencies of the PI's cards and their conflicts.
  def dependencies
    @dependencies ||= PiBoardDependencies.new(context, cells.values.flatten)
  end

  # The level of each dependency (PB-608): red, orange, blue or none.
  def dependency_levels
    @dependency_levels ||= PiBoardDependencyLevels.new(dependencies, forecast)
  end

  # When the work in each person's lane is forecast to be done.
  def forecast
    @forecast ||= PiBoardForecast.new(context, cells.values.flatten, capacities, dependencies)
  end

  # Changes whenever a card, a PI-Feature, a column, a row, a lane, a capacity,
  # an absence or a dependency changes, so the board can ask cheaply whether it shows the
  # current state: it loads no cards.
  def stamp
    @stamp ||= build_stamp
  end

  # See #stamp; computed once per grid, as the board's refresh and its cache key both need it.
  def build_stamp
    cards = planned_tasks.or(unplanned_tasks)
    Digest::SHA256.hexdigest(
      [self.class.issues_stamp(cards),
       self.class.issues_stamp(@scope.features),
       pi.iterations.map { |iteration| [iteration.id, iteration.version.updated_on.to_f] },
       PiBoardMilestones.new(context, pi).stamp,
       context.teams.map(&:id),
       lane_stamp,
       capacities.stamp,
       context.absences.stamp,
       PiBoardDependencies.relations(context.settings, cards.select(:id)).pick(Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(issue_relations.id), 0)')),
       (PiBoardGrid.new(context, spillover_source, @scope).planned_stamp if spillover_source)].to_json
    )
  end

  # The lanes of the people view (PB-208): per team a header with a lane per member
  # of the team (PiBoardContext#members), the other assignees of its cards, and an
  # "Unassigned" lane if the team has cards without assignee. "No team" comes last
  # and only if it has lanes. A person without a team has a lane only while cards
  # of the PI's iterations are assigned to them, unless everyone is shown (PB-212):
  # stakeholders and viewers are members too.
  def lane_groups(everyone: false)
    (@lane_groups ||= {})[everyone] ||= build_lane_groups(everyone)
  end

  # The cards in the lane of a person (nil: "Unassigned") of a team in an iteration.
  def lane_cards(team, principal, iteration)
    lane_cells.fetch([team&.id, principal&.id, iteration&.id], [])
  end

  private

  # The PI before this one while this one has not started, or nil. Without a
  # start date of its own the PI starts the day after the previous one ends.
  def spillover_source
    return @spillover_source if defined?(@spillover_source)

    previous = context.pi_before(pi)
    start = pi.start_date || previous&.end_date&.next_day
    @spillover_source = (previous if start && start > User.current.today)
  end

  def lane_cells
    @lane_cells ||= placed_cards.each_with_object({}) do |(card, team, iteration), cells|
      next unless iteration

      principal = card.assigned_to
      lane_team = principal ? lane_team_of(principal) : team
      (cells[[lane_team&.id, principal&.id, iteration.id]] ||= []) << card
    end.transform_values { |cards| context.in_work_order(cards) }
  end

  def lane_team_of(principal)
    principal.is_a?(User) ? context.team_of(principal) : nil
  end

  def build_lane_groups(everyone)
    (context.teams + [nil]).filter_map do |team|
      members = context.members(team)
      members = members.select { |person| assigned?(team, person) } if team.nil? && !everyone
      lanes = (members + other_assignees(team, members)).map { |principal| Lane.new(principal: principal, team: team) }
      lanes << Lane.new(principal: nil, team: team) if unassigned_cards?(team)
      next if team.nil? && lanes.empty?

      LaneGroup.new(team: team, lanes: lanes)
    end
  end

  # Whether the team has cards without assignee on the iterations.
  def unassigned_cards?(team)
    assigned?(team, nil)
  end

  # Whether cards on the iterations are in the lane of the person (nil: nobody) of the team.
  def assigned?(team, person)
    lane_cells.keys.any? { |team_id, principal_id, _| team_id == team&.id && principal_id == person&.id }
  end

  # Assignees of the team's cards who are no member of it, e.g. a group or someone who left.
  def other_assignees(team, members)
    ids = lane_cells.keys.filter_map { |team_id, principal_id, _| principal_id if team_id == team&.id }.uniq
    Principal.where(id: ids - members.map(&:id)).to_a.sort_by { |principal| principal.name.to_s.downcase }
  end

  # The members of the teams: a lane appears or goes when someone joins or leaves.
  def lane_stamp
    return [] unless context.person_lanes?

    (context.teams + [nil]).map { |team| [team&.id, context.members(team).map(&:id)] }
  end

  def capacities
    @capacities ||= PiBoardCapacities.new(context, pi)
  end

  # All tasks of the PI's iterations, whatever their status, and as "Unplanned"
  # the open tasks without an iteration that are not planned for another PI.
  def cells
    @cells ||= tasks.to_a.tap { |loaded| context.preload_custom_values(loaded) }.each_with_object({}) do |task, cells|
      iteration = context.iteration_of(task)
      next unless iteration ? iteration.pi_name == pi.name : unplanned?(task)

      (cells[[context.team_for(task)&.id, iteration&.id]] ||= []) << task
    end.transform_values { |cards| context.in_work_order(cards) }
  end

  def unplanned?(task)
    !task.closed? && [nil, pi.name].include?(context.pi_of(task))
  end

  # The candidates for the cells. Both sides of #or join the status, as it
  # requires. Their custom values are loaded by the context, only those of the
  # board's fields and without a record per value (PB-1003).
  def tasks
    (@only ? planned_tasks : planned_tasks.or(unplanned_tasks))
                 .preload(:project, :tracker, :status, :priority, :assigned_to)
                 .order(:id)
  end

  # The tasks planned in the iterations of the PI (or in only that one): by target
  # version, or with iterations in custom fields by their PI and iteration fields.
  def planned_tasks
    tasks = @scope.tasks.joins(:status)
    if context.settings.iteration_source != 'custom_field'
      return tasks.where(fixed_version_id: (@only ? [@only] : pi.iterations).map(&:id))
    end

    fields = @only ? context.iteration_attributes(@only) : context.pi_attributes(pi.name)
    fields['custom_field_values'].reduce(tasks) do |planned, (field_id, value)|
      planned.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                   .select(:customized_id))
    end
  end

  def unplanned_tasks
    tasks = @scope.tasks.open
    context.settings.iteration_source == 'custom_field' ? tasks : tasks.where(fixed_version_id: nil)
  end
end
