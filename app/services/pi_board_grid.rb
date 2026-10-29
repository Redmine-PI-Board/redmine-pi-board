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

  private

  def cells
    @cells ||= tasks.group_by { |task| [context.team_for(task)&.id, task.fixed_version_id] }
  end

  # All tasks of the PI's iterations, whatever their status, and the open tasks
  # without an iteration. Both sides join the status, as Relation#or requires.
  def tasks
    @scope.tasks.joins(:status).where(fixed_version_id: pi.iterations.map(&:id))
          .or(@scope.tasks.open.where(fixed_version_id: nil))
          .preload(:project, :tracker, :status, :assigned_to, custom_values: :custom_field)
          .order(:id)
  end
end
