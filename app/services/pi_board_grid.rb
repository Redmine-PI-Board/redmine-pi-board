# The cards of one PI on the board, grouped into cells by team row and
# iteration column. Everything is read from Redmine when the grid is built, so
# the board always shows the current state, including changes made outside it.
class PiBoardGrid
  # A lane of the people view (PB-208); principal nil is the "Unassigned" lane.
  Lane = Data.define(:principal, :team)
  LaneGroup = Data.define(:team, :lanes)

  attr_reader :context, :pi

  def initialize(context, pi, scope)
    @context = context
    @pi = pi
    @scope = scope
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
                            .values.flatten.sort_by { |task| sort_key(task) }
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

  # The cell's estimated hours and the number of its cards without an estimate.
  def load(team, iteration)
    estimates = cards(team, iteration).map { |card| context.estimate_of(card) }
    { hours: estimates.compact.sum, unestimated: estimates.count(&:nil?) }
  end

  # Changes whenever a card, a column or a row changes, so the board can ask
  # cheaply whether it shows the current state.
  def stamp
    tasks = planned_tasks.or(unplanned_tasks).order(:id).pluck(:id, :lock_version)
    Digest::SHA256.hexdigest(
      [tasks,
       PiBoardDependencies.stamp_part(context.settings, tasks.map(&:first)),
       @scope.features.order(:id).pluck(:id, :lock_version),
       pi.iterations.map { |iteration| [iteration.id, iteration.version.updated_on.to_f] },
       context.teams.map(&:id),
       lane_stamp].to_json
    )
  end

  def sort_key(task)
    PiBoardOrder.key(context, task)
  end

  # The lanes of the people view (PB-208): per team a header with a lane per member
  # of the team (PiBoardContext#members), the other assignees of its cards, and an
  # "Unassigned" lane for the team's cards without assignee. "No team" comes last
  # and only if it has members or cards.
  def lane_groups
    @lane_groups ||= build_lane_groups
  end

  # The cards in the lane of a person (nil: "Unassigned") of a team in an iteration.
  def lane_cards(team, principal, iteration)
    lane_cells.fetch([team&.id, principal&.id, iteration&.id], [])
  end

  private

  def lane_cells
    @lane_cells ||= placed_cards.each_with_object({}) do |(card, team, iteration), cells|
      next unless iteration

      principal = card.assigned_to
      lane_team = principal ? lane_team_of(principal) : team
      (cells[[lane_team&.id, principal&.id, iteration.id]] ||= []) << card
    end.tap { |cells| cells.each_value { |cards| cards.sort_by! { |card| sort_key(card) } } }
  end

  def lane_team_of(principal)
    principal.is_a?(User) ? context.team_of(principal) : nil
  end

  def build_lane_groups
    (context.teams + [nil]).filter_map do |team|
      members = context.members(team)
      others = other_assignees(team, members)
      next if team.nil? && members.empty? && others.empty? && lane_cells.keys.none? { |key| key.first.nil? }

      lanes = (members + others).map { |principal| Lane.new(principal: principal, team: team) }
      LaneGroup.new(team: team, lanes: lanes + [Lane.new(principal: nil, team: team)])
    end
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

  # All tasks of the PI's iterations, whatever their status, and as "Unplanned"
  # the open tasks without an iteration that are not planned for another PI.
  def cells
    @cells ||= tasks.each_with_object({}) do |task, cells|
      iteration = context.iteration_of(task)
      next unless iteration ? iteration.pi_name == pi.name : unplanned?(task)

      (cells[[context.team_for(task)&.id, iteration&.id]] ||= []) << task
    end.tap { |cells| cells.each_value { |cards| cards.sort_by! { |card| sort_key(card) } } }
  end

  # Ranked cards first in rank order, then the others by priority (highest
  # first) and issue number.
  def sort_key(task)
    rank = context.rank_of(task)
    [rank ? 0 : 1, rank || 0.0, -(task.priority&.position || 0), task.id]
  end

  def unplanned?(task)
    !task.closed? && [nil, pi.name].include?(context.pi_of(task))
  end

  # The candidates for the cells. Both sides of #or join the status, as it
  # requires.
  def tasks
    planned_tasks.or(unplanned_tasks)
                  .preload(:project, :tracker, :status, :priority, :assigned_to, custom_values: :custom_field)
                 .order(:id)
  end

  # With iterations in custom fields: the tasks whose PI fields name this PI.
  def planned_tasks
    tasks = @scope.tasks.joins(:status)
    return tasks.where(fixed_version_id: pi.iterations.map(&:id)) if context.settings.iteration_source != 'custom_field'

    context.pi_attributes(pi.name)['custom_field_values'].reduce(tasks) do |planned, (field_id, value)|
      planned.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                   .select(:customized_id))
    end
  end

  def unplanned_tasks
    tasks = @scope.tasks.open
    context.settings.iteration_source == 'custom_field' ? tasks : tasks.where(fixed_version_id: nil)
  end
end
