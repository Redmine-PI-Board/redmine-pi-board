# frozen_string_literal: true

# The cards of one PI on the board, grouped into cells by team row and
# iteration column: from a snapshot of the board (PiBoardSnapshot), or read from
# Redmine when the grid is built.
class PiBoardGrid
  # A lane of the people view; principal nil is the "Unassigned" lane.
  Lane = Data.define(:principal, :team)
  LaneGroup = Data.define(:team, :lanes)

  attr_reader :context, :pi, :scope

  # only: an iteration of the PI to load the cards of, instead of the whole PI. A
  # move ranks the card among the cards of its new cell, which needs that
  # one iteration only.
  # ids: the cards to load, instead of all of the PI's.
  # snapshot: where the cards are, so nothing is read.
  def initialize(context, pi, scope, only: nil, ids: nil, snapshot: nil)
    @context = context
    @pi = pi
    @scope = scope
    @only = only
    @ids = ids
    @snapshot = snapshot
  end

  # The team rows; nil is the "No team" row, shown only when it has cards on the
  # iterations (tasks without an iteration are in the PI backlog).
  def teams
    @teams ||= context.teams + (cells.each_key.any? { |team_id, iteration_id| team_id.nil? && iteration_id } ? [nil] : [])
  end

  # The iteration columns of the board in order. Tasks without an iteration
  # have no column: the PI backlog shows them.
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
    @all_cards ||= placed_cards.map(&:first)
  end

  # While the PI has not started, the open tasks still planned in the
  # iterations of the PI before it, in work order. They will probably spill
  # over, so the PI backlog lists them with the new work. They are no cards of
  # this PI: they count in no load and no finding until they are moved here.
  def expected_spillovers
    @expected_spillovers ||= context.in_work_order(spillover_source ? loaded_tasks.select { |task| expected_spillover?(task) } : [])
  end

  # The issues that can be cards of the PI, as a query: those planned in its
  # iterations, the open ones without an iteration and, before the PI starts, the
  # open ones of the PI before it. Not every one is placed (see #placed_cards and
  # #expected_spillovers). Kept, as Redmine queries the user's groups and roles
  # each time it writes the visibility condition; never loaded, only queried.
  def candidate_tasks
    @candidate_tasks ||= planned_tasks.or(unplanned_tasks)
  end

  # Whether a task is one of #candidate_tasks, for one that was read already.
  def candidate?(task)
    return true if (context.iterations_in_versions? ? context.iteration_of(task)&.pi_name : context.pi_of(task)) == pi.name
    return false if task.closed?

    !context.iterations_in_versions? || [nil, *spillover_source&.iterations&.map(&:id)].include?(task.fixed_version_id)
  end

  # The issues the user may see at the ends of the candidates' dependencies
  # outside the board's projects.
  def outside_partners
    relations = PiBoardDependencies.relations(context.settings, candidate_tasks.select(:id))
    ends = Issue.where(id: relations.select(:issue_from_id)).or(Issue.where(id: relations.select(:issue_to_id)))
    Issue.visible(@scope.user).where(id: ends.select(:id)).where.not(project_id: @scope.projects.select(:id))
  end

  # Load against capacity of the PI's cells, people and teams.
  def loads
    @loads ||= PiBoardLoads.new(context, all_cards, capacities)
  end

  # The dependencies of the PI's cards.
  def dependencies
    @dependencies ||= PiBoardDependencies.new(context, all_cards, snapshot: @snapshot)
  end

  # The level of each dependency: red, orange, blue or none.
  def dependency_levels
    @dependency_levels ||= PiBoardDependencyLevels.new(dependencies, forecast)
  end

  # When the work in each person's lane is forecast to be done.
  def forecast
    @forecast ||= PiBoardForecast.new(context, all_cards, capacities, dependencies)
  end

  # The releases of the PI, read once for the checks and the data.
  def milestones
    @milestones ||= @snapshot&.milestones || PiBoardMilestones.new(context, pi)
  end

  def capacities
    @capacities ||= @snapshot&.capacities || PiBoardCapacities.new(context, pi)
  end

  # The name of the PI whose open tasks the PI backlog lists: the day the PI starts, none.
  def expected_spillovers_of = spillover_source&.name

  # The row of a card's person in the people view: the team of a user (nil:
  # "No team"), no team for a group, and the card's team row without an
  # assignee ("Unassigned" of that team).
  def lane_team_of(principal, team)
    if principal
      context.team_of(principal) if principal.is_a?(User)
    else
      team
    end
  end

  # The lanes of the people view: per team a header with a lane per member
  # of the team (PiBoardContext#members), the other assignees of its cards, and an
  # "Unassigned" lane if the team has cards without assignee. "No team" comes last
  # and only if it has lanes. A person without a team has a lane only while cards
  # of the PI's iterations are assigned to them, unless everyone is shown:
  # stakeholders and viewers are members too.
  def lane_groups(everyone: false)
    (@lane_groups ||= {})[everyone] ||= build_lane_groups(everyone)
  end

  # Everyone with a lane, by name: the members of the teams and whoever else is assigned a task of the
  # PI's iterations. Read without loading a card.
  def people
    others = Principal.where(id: planned_tasks.select(:assigned_to_id))
    (context.teams.flat_map { |team| context.members(team) } | others).sort_by { |person| person.name.to_s.downcase }
  end

  # The cards in the lane of a person (nil: "Unassigned") of a team in an iteration.
  def lane_cards(team, principal, iteration)
    lane_cells.fetch([team&.id, principal&.id, iteration&.id], [])
  end

  private

  def expected_spillover?(task)
    !task.closed? && context.iteration_of(task)&.pi_name == spillover_source.name
  end

  # The PI before this one while this one has not started, or nil. Without a
  # start date of its own the PI starts the day after the previous one ends.
  def spillover_source
    return @spillover_source if defined?(@spillover_source)

    previous = context.pi_before(pi)
    start = pi.start_date || previous&.end_date&.next_day
    @spillover_source = (previous if start && start > User.current.today)
  end

  def lane_cells
    @lane_cells ||= lane_cells_unordered.transform_values { |cards| context.in_work_order(cards) }
  end

  def lane_cells_unordered
    placed_cards.each_with_object({}) do |(card, team, iteration), cells|
      next unless iteration

      principal = card.assigned_to
      (cells[[lane_team_of(principal, team)&.id, principal&.id, iteration.id]] ||= []) << card
    end
  end

  def build_lane_groups(everyone)
    (context.teams + [nil]).filter_map do |team|
      lanes = lanes_of(team, everyone)
      LaneGroup.new(team: team, lanes: lanes) unless team.nil? && lanes.empty?
    end
  end

  # The lanes of a team (nil: "No team"): its members, the other assignees of
  # its cards and "Unassigned". Of "No team", only the people with cards, unless
  # everyone is shown.
  def lanes_of(team, everyone)
    with_cards = lane_people.fetch(team&.id, [])
    members = context.members(team)
    members = members.select { |person| with_cards.include?(person) } if team.nil? && !everyone
    others = (with_cards.to_a.compact - members).sort_by { |principal| principal.name.to_s.downcase }
    unassigned = with_cards.include?(nil) ? [nil] : []
    (members + others + unassigned).map { |principal| Lane.new(principal: principal, team: team) }
  end

  # The people with cards on the iterations by the team of their lane, nil for "Unassigned".
  def lane_people
    @lane_people ||= placed_cards.each_with_object({}) do |(card, team, iteration), people|
      (people[lane_team_of(card.assigned_to, team)&.id] ||= Set.new) << card.assigned_to if iteration
    end
  end

  # All tasks of the PI's iterations, whatever their status, and as "Unplanned"
  # the open tasks without an iteration that are not planned for another PI.
  def cells
    @cells ||= cells_unordered.transform_values { |cards| context.in_work_order(cards) }
  end

  def cells_unordered
    loaded_tasks.each_with_object({}) do |task, cells|
      iteration = context.iteration_of(task)
      next unless iteration ? iteration.pi_name == pi.name : unplanned?(task)

      (cells[[context.team_for(task)&.id, iteration&.id]] ||= []) << task
    end
  end

  def unplanned?(task)
    !task.closed? && [nil, pi.name].include?(context.pi_of(task))
  end

  # The candidates with the values of the board's fields: the cells and the expected spillovers.
  def loaded_tasks
    @loaded_tasks ||= @snapshot ? @snapshot.tasks.values : tasks.to_a.tap { |loaded| context.preload_custom_values(loaded) }
  end

  # The candidates for the cells. Both sides of #or join the status, as it
  # requires. Their custom values are loaded by the context, only those of the
  # board's fields and without a record per value.
  def tasks
    tasks = PiBoardVersion.with(@only ? planned_tasks : candidate_tasks)
                          .preload(:project, :tracker, :status, :priority, :assigned_to).order(:id)
    @ids ? tasks.where(id: @ids) : tasks
  end

  # The tasks planned in the iterations of the PI (or in only that one): by target
  # version, or with iterations in custom fields by their PI and iteration fields.
  def planned_tasks
    tasks = @scope.tasks.joins(:status)
    if context.iterations_in_versions?
      return tasks.where(fixed_version_id: (@only ? [@only] : pi.iterations).map(&:id))
    end

    fields = @only ? context.iteration_attributes(@only) : context.pi_attributes(pi.name)
    fields['custom_field_values'].reduce(tasks) do |planned, (field_id, value)|
      planned.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                   .select(:customized_id))
    end
  end

  # The open tasks without an iteration and those of the PI before while they are
  # expected to spill over; with iterations in custom fields all open tasks.
  def unplanned_tasks
    tasks = @scope.tasks.open
    context.iterations_in_versions? ? tasks.where(fixed_version_id: [nil, *spillover_source&.iterations&.map(&:id)]) : tasks
  end
end
