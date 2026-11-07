# The cards of one PI on the board, grouped into cells by team row and
# iteration column. Everything is read from Redmine when the grid is built, so
# the board always shows the current state, including changes made outside it.
class PiBoardGrid
  attr_reader :context, :pi

  def initialize(context, pi, scope)
    @context = context
    @pi = pi
    @scope = scope
  end

  # The team rows; nil is the "No team" row, shown only when it has cards.
  def teams
    @teams ||= context.teams + (cells.each_key.any? { |team_id, _| team_id.nil? } ? [nil] : [])
  end

  # The iteration columns in order; nil is the "Unplanned" column.
  def iterations
    pi.iterations + [nil]
  end

  def cards(team, iteration)
    cells.fetch([team&.id, iteration&.id], [])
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
       pi.iterations.map { |iteration| [iteration.id, iteration.version.updated_on.to_f] },
       context.teams.map(&:id)].to_json
    )
  end

  private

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
