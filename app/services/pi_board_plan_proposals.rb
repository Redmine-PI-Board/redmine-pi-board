# frozen_string_literal: true

# A proposed plan for the unplanned tasks of a PI: every open task of
# the PI's PI-Features without an iteration, by the rank of its feature in the
# PI backlog and then its own work order, goes to the first open iteration
# after its predecessors (planned or proposed before) in which its person still
# has room (PiBoardPlanner). A task without an assignee gets the person of its
# team who has room the earliest, the one with the most room then; without a
# team, or without "Team of a person", it stays unassigned and only gets an
# iteration. Only proposes; the user applies the moves through the board's
# write path.
class PiBoardPlanProposals
  def initialize(grid)
    @grid = grid
    @context = grid.context
    @features = PiBoardFeatures.new(grid.context, grid.pi, grid.scope, grid)
    @planner = PiBoardPlanner.new(grid)
  end

  # PiBoardPlanner::Proposal of each task, in the order to apply them.
  def proposals
    @proposals ||= @planner.in_dependency_order(tasks).map { |task| propose(task) }
  end

  private

  def tasks
    features = @features.pi_features.preload(:priority, custom_values: :custom_field).to_a
    rank = @context.in_work_order(features).each_with_index.to_h { |feature, i| [feature.id, i] }
    @grid.backlog_cards.select { |task| rank.key?(task.parent_id) }
         .sort_by { |task| [rank[task.parent_id], @context.work_order_key(task)] }
  end

  def propose(task)
    unplaced = @planner.predecessors(task).reject { |predecessor| predecessor.closed? || @planner.iteration_of(predecessor) }
    return proposal(task, nil, nil, unplaced.map { |predecessor| [predecessor, nil, nil] }, :predecessor_unplaced) if unplaced.any?

    bounds = @planner.bounds(task)
    person, to = place(task, @planner.days_of(task), bounds)
    @planner.book(task, person, to) if to
    proposal(task, person, to, bounds, (:no_room unless to))
  end

  def proposal(task, person, to, waits_for, problem)
    person ||= task.assigned_to
    PiBoardPlanner::Proposal.new(task: task, from: nil, to: to, assignee: person, assign: person != task.assigned_to,
                                 waits_for: waits_for, problem: problem)
  end

  # [person, iteration]: the task's own assignee, or the person of its team
  # who has room the earliest and then the most; [nil, iteration] without
  # candidates; iteration nil if nothing fits.
  def place(task, days, bounds)
    return [task.assigned_to, @planner.first_fit(task.assigned_to, days, bounds)] if task.assigned_to

    people = candidates(task)
    return [nil, @planner.first_fit(nil, days, bounds)] if people.empty?

    fits = people.filter_map { |person| (to = @planner.first_fit(person, days, bounds)) && [person, to] }
    fits.min_by { |person, to| [@planner.position(to), -room(person, to)] } || [nil, nil]
  end

  # The days left for a person; for one without a capacity the days planned
  # taken off nothing, so such people take turns.
  def room(person, iteration)
    @planner.free(person, iteration) || -@planner.used(person, iteration)
  end

  # The people of the task's team who may be assigned to it.
  def candidates(task)
    team = @context.team_for(task)
    return [] unless team && @context.person_lanes?

    @context.members(team) & task.project.assignable_users(task.tracker)
  end
end
