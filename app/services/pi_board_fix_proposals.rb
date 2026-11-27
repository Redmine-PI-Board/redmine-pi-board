# frozen_string_literal: true

# Proposals to fix the red dependencies of a PI (PB-804): every open task of
# the PI's iterations that waits for a task planned in the same or a later
# iteration, or that is forecast to start before it is done, is proposed for
# the first open iteration after its predecessors in which its person has
# room (PiBoardPlanner). Tasks are taken in dependency order and later ones
# see the moves of earlier ones, so a chain A → B → C is fixed in one go: a
# task whose predecessor is moved up to or past its iteration moves too. Only
# proposes; the user applies the moves through the board's write path.
class PiBoardFixProposals
  def initialize(grid)
    @grid = grid
    @planner = PiBoardPlanner.new(grid)
  end

  # PiBoardPlanner::Proposal of each task to move, in the order to apply them.
  def proposals
    @proposals ||= @planner.in_dependency_order(tasks).filter_map { |task| propose(task) }
  end

  private

  # The open tasks of the PI's iterations, in work order.
  def tasks
    @grid.context.in_work_order(@grid.placed_cards.filter_map { |task, _, iteration| task if iteration && !task.closed? })
  end

  def propose(task)
    from = @planner.iteration_of(task)
    return unless needs_move?(task, from)

    bounds = @planner.bounds(task)
    to = @planner.first_fit(task.assigned_to, @planner.days_of(task), bounds)
    @planner.book(task, task.assigned_to, to) if to
    PiBoardPlanner::Proposal.new(task: task, from: from, to: to, assignee: task.assigned_to, assign: false,
                                 waits_for: bounds, problem: (:no_room unless to))
  end

  # A red dependency, or a predecessor proposed for the task's iteration or a later one.
  def needs_move?(task, from)
    @planner.dependencies_of(task).any? do |dependency|
      @grid.dependency_levels.of(dependency) == :red ||
        (@planner.moved?(dependency.predecessor) &&
         @planner.position(@planner.iteration_of(dependency.predecessor)) >= @planner.position(from))
    end
  end
end
