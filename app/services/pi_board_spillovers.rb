# frozen_string_literal: true

# The spillover review of an iteration (PB-701): its unfinished tasks, by team,
# so that the team can decide what to carry over. The tasks are the board's
# cards of that iteration, so the review never differs from the board.
class PiBoardSpillovers
  Group = Data.define(:team, :tasks)

  attr_reader :iteration

  def initialize(context, iteration, scope)
    @context = context
    @iteration = iteration
    @scope = scope
  end

  # The open tasks of the iteration in work order.
  def tasks
    @tasks ||= @context.in_work_order(
      grid.placed_cards.filter_map { |task, _, iteration| task if iteration&.id == @iteration.id && !task.closed? }
    )
  end

  # The tasks by team row, in the board's order; "No team" last. Teams without
  # unfinished tasks are left out.
  def groups
    @groups ||= (@context.teams + [nil]).filter_map do |team|
      tasks = self.tasks.select { |task| @context.team_for(task) == team }
      Group.new(team: team, tasks: tasks) if tasks.any?
    end
  end

  # The PI-Feature of a task, or nil: its parent if that is a feature the user
  # may see.
  def feature_of(task)
    features[task.parent_id]
  end

  private

  def grid
    PiBoardGrid.new(@context, @context.pi(@iteration.pi_name), @scope)
  end

  def features
    @features ||= @scope.features.where(id: tasks.filter_map(&:parent_id).uniq).index_by(&:id)
  end
end
