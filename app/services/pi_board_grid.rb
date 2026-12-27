# frozen_string_literal: true

# The cards of one PI on the board, grouped into cells by team row and
# iteration column. Everything is read from Redmine when the grid is built, so
# the board always shows the current state, including changes made outside it.
class PiBoardGrid
  # A lane of the people view; principal nil is the "Unassigned" lane.
  Lane = Data.define(:principal, :team)
  LaneGroup = Data.define(:team, :lanes)

  attr_reader :context, :pi, :scope

  # only: an iteration of the PI to load the cards of, instead of the whole PI. A
  # move ranks the card among the cards of its new cell, which needs that
  # one iteration only.
  # ids: the cards to load, instead of all of the PI's; the board's update by
  # changes builds the parts a change affects from these alone, with
  # the rows of the whole board (lanes: [team id, principal id] of the lanes with
  # cards; no_team: whether the "No team" row has cards).
  def initialize(context, pi, scope, only: nil, ids: nil, lanes: nil, no_team: nil)
    @context = context
    @pi = pi
    @scope = scope
    @only = only
    @ids = ids
    @lanes = lanes
    @no_team = no_team
  end

  # The team rows; nil is the "No team" row, shown only when it has cards on the
  # iterations (tasks without an iteration are in the PI backlog).
  def teams
    @teams ||= begin
      no_team = @no_team.nil? ? cells.each_key.any? { |team_id, iteration_id| team_id.nil? && iteration_id } : @no_team
      context.teams + (no_team ? [nil] : [])
    end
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
    placed_cards.map(&:first)
  end

  # While the PI has not started, the open tasks still planned in the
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
  # number and lock version of every issue (2,250 cards are checked by
  # every open board at every refresh).
  # The assignees are summed too: Redmine clears them in bulk, without changing
  # the lock versions, when someone leaves a project.
  def self.issues_stamp(issues)
    issues.pick(Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(issues.id), 0)'),
                Arel.sql('COALESCE(SUM(issues.lock_version), 0)'), Arel.sql('MAX(issues.updated_on)'),
                Arel.sql('COALESCE(SUM(issues.assigned_to_id), 0)'))
  end

  # What the board's update by changes checks its changes against:
  # for every candidate card what changes with each save of it, { id =>
  # [lock version, updated on, assignee] }, and the dependencies with their ends,
  # { relation id => [from, to] }.
  def versions
    { cards: versions_of(candidate_tasks),
      relations: candidate_relations.pluck(:id, :issue_from_id, :issue_to_id).to_h { |id, *ends| [id, ends] } }
  end

  # The versions (#versions) of the candidate cards with these ids as they are
  # now: read past Rails' query cache, which a request keeps for all of its run
  # and no change of another process clears. The update by changes compares
  # them with those it read before (PiBoardStateUpdate#part_build).
  def versions_now(ids)
    ActiveRecord::Base.uncached { versions_of(candidate_tasks.where(id: ids)) }
  end

  # The issues that can be cards of the PI, as a query: those planned in its
  # iterations and the open ones without an iteration. Not every one is placed
  # (see #placed_cards). Kept, as Redmine queries the user's groups and roles
  # each time it writes the visibility condition; never loaded, only queried.
  def candidate_tasks
    @candidate_tasks ||= planned_tasks.or(unplanned_tasks)
  end

  # The issues the user may see at the ends of the candidates' dependencies
  # outside the board's projects. A change of theirs is logged only for the
  # boards of their own projects (PiBoardChangeHooks).
  def outside_partners
    @outside_partners ||= begin
      relations = candidate_relations
      ends = Issue.where(id: relations.select(:issue_from_id)).or(Issue.where(id: relations.select(:issue_to_id)))
      Issue.visible(@scope.user).where(id: ends.select(:id)).where.not(project_id: @scope.projects.select(:id))
    end
  end

  # Load against capacity of the PI's cells, people and teams.
  def loads
    @loads ||= PiBoardLoads.new(context, cells.values.flatten, capacities)
  end

  # The dependencies of the PI's cards.
  def dependencies
    @dependencies ||= PiBoardDependencies.new(context, cells.values.flatten)
  end

  # The level of each dependency: red, orange, blue or none.
  def dependency_levels
    @dependency_levels ||= PiBoardDependencyLevels.new(dependencies, forecast)
  end

  # When the work in each person's lane is forecast to be done.
  def forecast
    @forecast ||= PiBoardForecast.new(context, cells.values.flatten, capacities, dependencies)
  end

  # Changes whenever a card, a PI-Feature, a column, a row, a lane, a capacity,
  # an absence or a dependency changes, and loads no cards. Names a full build
  # (PiBoardState); its parts are what the state checks.
  def stamp
    @stamp ||= Digest::SHA256.hexdigest(stamp_parts.to_json)
  end

  # The parts of #stamp: the cards, their dependencies and everything else on
  # the board. The board's update by changes handles changes of cards
  # and dependencies and rebuilds when anything else changed.
  def stamp_parts
    @stamp_parts ||= { cards: self.class.issues_stamp(candidate_tasks),
                       relations: candidate_relations.pick(Arel.sql('COUNT(*)'), Arel.sql('COALESCE(SUM(issue_relations.id), 0)')),
                       rest: Digest::SHA256.hexdigest(other_stamp_parts.to_json) }
  end

  # The releases of the PI (PiBoardMilestones), read once for the stamp and the data.
  def milestones
    @milestones ||= PiBoardMilestones.new(context, pi)
  end

  # The row of a card's person in the people view: the team of a user (nil:
  # "No team"), no team for a group, and the card's team row without an
  # assignee ("Unassigned" of that team). The board's update by changes
  # finds the lanes with this rule, so they are the ones the board shows.
  def lane_team_of(principal, team)
    if principal
      context.team_of(principal) if principal.is_a?(User)
    else
      team
    end
  end

  # Whether the PI backlog lists the open tasks of the PI before: until
  # this PI starts.
  def expected_spillovers?
    !spillover_source.nil?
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

  # The cards in the lane of a person (nil: "Unassigned") of a team in an iteration.
  def lane_cards(team, principal, iteration)
    lane_cells.fetch([team&.id, principal&.id, iteration&.id], [])
  end

  # The lane groups of the people view for the lanes that have cards on the
  # iterations, as [team id, principal id] (principal nil: "Unassigned"). Also
  # what the board's update by changes compares with the lanes it shows.
  def self.lane_groups_of(context, lane_keys, everyone)
    lane_keys = lane_keys.to_set
    (context.teams + [nil]).filter_map do |team|
      lanes = lanes_of(context, team, lane_keys, everyone)
      LaneGroup.new(team: team, lanes: lanes) unless team.nil? && lanes.empty?
    end
  end

  # The lanes of a team (nil: "No team"): its members, the other assignees of
  # its cards and "Unassigned". Of "No team", only the people with cards, unless
  # everyone is shown.
  def self.lanes_of(context, team, lane_keys, everyone)
    members = context.members(team)
    members = members.select { |person| lane_keys.include?([team&.id, person.id]) } if team.nil? && !everyone
    lanes = (members + other_assignees(team, lane_keys, members)).map { |principal| Lane.new(principal: principal, team: team) }
    lanes << Lane.new(principal: nil, team: team) if lane_keys.include?([team&.id, nil])
    lanes
  end

  # Assignees of the team's cards who are no member of it, e.g. a group or someone who left, by name.
  def self.other_assignees(team, lane_keys, members)
    ids = lane_keys.filter_map { |team_id, principal_id| principal_id if team_id == team&.id && principal_id }.uniq
    Principal.where(id: ids - members.map(&:id)).to_a.sort_by { |principal| principal.name.to_s.downcase }
  end
  private_class_method :lanes_of, :other_assignees

  private

  # What changes with each save of these tasks: { id => [lock version, updated on, assignee] }.
  def versions_of(tasks)
    tasks.pluck(:id, :lock_version, :updated_on, :assigned_to_id).to_h { |id, *version| [id, version] }
  end

  # Everything on the board but its cards and dependencies, for #stamp_parts:
  # the PI-Features, the dependency partners outside the board's projects,
  # columns, releases, rows, lanes, capacities, absences and, before the PI
  # starts, the tasks of the PI before.
  def other_stamp_parts
    [self.class.issues_stamp(@scope.features),
     self.class.issues_stamp(outside_partners),
     pi.iterations.map { |iteration| [iteration.id, iteration.record.updated_on.to_f] },
     milestones.stamp,
     context.teams.map(&:id),
     lane_stamp,
     capacities.stamp,
     context.absences.stamp,
     (PiBoardGrid.new(context, spillover_source, @scope).planned_stamp if spillover_source)]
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
    keys = @lanes || lane_cells.keys.map { |team_id, principal_id, _| [team_id, principal_id] }
    self.class.lane_groups_of(context, keys, everyone)
  end

  # The members of the teams: a lane appears or goes when someone joins or leaves.
  def lane_stamp
    return [] unless context.person_lanes?

    (context.teams + [nil]).map { |team| [team&.id, context.members(team).map(&:id)] }
  end

  def capacities
    @capacities ||= PiBoardCapacities.new(context, pi)
  end

  # The dependencies of the candidates, as a query: #versions must find exactly
  # those #stamp_parts counts.
  def candidate_relations
    @candidate_relations ||= PiBoardDependencies.relations(context.settings, candidate_tasks.select(:id))
  end

  # All tasks of the PI's iterations, whatever their status, and as "Unplanned"
  # the open tasks without an iteration that are not planned for another PI.
  def cells
    @cells ||= cells_unordered.transform_values { |cards| context.in_work_order(cards) }
  end

  def cells_unordered
    tasks.to_a.tap { |loaded| context.preload_custom_values(loaded) }.each_with_object({}) do |task, cells|
      iteration = context.iteration_of(task)
      next unless iteration ? iteration.pi_name == pi.name : unplanned?(task)

      (cells[[context.team_for(task)&.id, iteration&.id]] ||= []) << task
    end
  end

  def unplanned?(task)
    !task.closed? && [nil, pi.name].include?(context.pi_of(task))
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

  def unplanned_tasks
    tasks = @scope.tasks.open
    context.iterations_in_versions? ? tasks.where(fixed_version_id: nil) : tasks
  end
end
