# frozen_string_literal: true

# Finds the iteration of a PI a task can go to, for the proposals of the plan
# check: the first one after the task's predecessors that is
# open and in which its person still has room for its load. It remembers the
# moves it was told of, so later tasks see the capacity earlier ones take and
# the iterations they go to. Only reads; it never changes an issue.
class PiBoardPlanner
  # A proposed move of a task: to the iteration to (nil: none fits, problem
  # says why), with assignee (nil: nobody), which is a change of the task's
  # assignee if assign is true. waits_for: [predecessor, its iteration, its
  # forecast end or nil] of the predecessors the iteration comes after.
  # problem: nil, :no_room or :predecessor_unplaced.
  Proposal = Data.define(:task, :from, :to, :assignee, :assign, :waits_for, :problem)

  # Guards the comparison of float days.
  EPSILON = 1e-6

  attr_reader :grid

  # today: iterations that ended before it are never proposed.
  def initialize(grid, today: User.current.today)
    @grid = grid
    @today = today
    @context = grid.context
    @booked = Hash.new(0.0)
    @moved = {}
  end

  # The iteration a task is planned in, or has been proposed for (#book).
  def iteration_of(task)
    @moved.fetch(task.id) { @context.iteration_of(task) }
  end

  # Whether a move of the task was booked.
  def moved?(task)
    @moved.key?(task.id)
  end

  # The days a task takes: its load, 0 without an estimate.
  def days_of(task)
    @context.load_of(task) || 0.0
  end

  # The board's dependencies a task depends by.
  def dependencies_of(task)
    (@dependencies ||= @grid.dependencies.all.group_by { |dependency| dependency.dependent.id }).fetch(task.id, [])
  end

  def predecessors(task)
    dependencies_of(task).map(&:predecessor)
  end

  # What a task must come after: [predecessor, iteration, forecast end] of the
  # predecessors with an iteration. The forecast end is known only for a
  # predecessor that stays where it is.
  def bounds(task)
    predecessors(task).filter_map do |predecessor|
      iteration = iteration_of(predecessor)
      [predecessor, iteration, (@grid.forecast.of(predecessor)&.end_date unless moved?(predecessor))] if iteration
    end
  end

  # The first iteration of the PI after all bounds (#bounds), that starts
  # after their forecast ends, is open (neither locked nor closed), has not
  # ended and in which the person (nil: nobody, who needs no room) has room for
  # the days; nil if none.
  def first_fit(person, days, bounds)
    after = bounds.filter_map { |_, iteration, _| position(iteration) }.max || -1
    not_before = bounds.filter_map(&:last).max
    @grid.columns.find do |iteration|
      position(iteration) > after && !iteration.locked? && !ended?(iteration) &&
        starts_after?(iteration, not_before) &&
        room?(person, iteration, days)
    end
  end

  # What is left of a person's capacity in an iteration after the cards there
  # and the moves booked, or nil if the person has no capacity set: such a
  # person, as on the board, is never over capacity.
  def free(person, iteration)
    capacity = @grid.loads.of_person(person, iteration).capacity
    capacity && (capacity - used(person, iteration))
  end

  # The days of a person's cards in an iteration and of the moves booked there.
  def used(person, iteration)
    @grid.loads.of_person(person, iteration).days + @booked[[person.id, iteration.id]]
  end

  def ended?(iteration)
    iteration.end_date.present? && iteration.end_date < @today
  end

  def room?(person, iteration, days)
    return true if person.nil? || days <= 0

    left = free(person, iteration)
    left.nil? || left + EPSILON >= days
  end

  # Takes a proposed move into account: the task is in iteration to from now
  # on, with the person's capacity there taken and that of its own iteration
  # (with its current assignee) freed.
  def book(task, person, to)
    days = days_of(task)
    from = iteration_of(task)
    @booked[[task.assigned_to_id, from.id]] -= days if from && task.assigned_to_id
    @booked[[person.id, to.id]] += days if person
    @moved[task.id] = to
  end

  # Where an iteration comes among all iterations of the board, over all PIs.
  def position(iteration)
    (@positions ||= @context.pis.flat_map(&:iterations).each_with_index.to_h { |found, i| [found.id, i] })[iteration.id]
  end

  # The tasks in an order in which each comes after its predecessors among
  # them; among those that are free to go next, the earlier one in the given
  # order. Tasks in a cycle keep their order at the end.
  def in_dependency_order(tasks)
    ids = tasks.to_set(&:id)
    waiting = tasks.to_h { |task| [task.id, predecessors_among(task, ids).size] }
    successors = successors_among(tasks, ids)
    order = tasks.each_with_index.to_h { |task, i| [task.id, i] }
    ready = tasks.select { |task| waiting[task.id].zero? }
    sorted = []
    # ponytail: picks the next task by a scan, O(n²); fine for the few hundred tasks of a PI, a heap if ever more.
    until ready.empty?
      task = ready.min_by { |candidate| order[candidate.id] }
      ready.delete(task)
      sorted << task
      successors[task.id].each do |id|
        waiting[id] -= 1
        ready << tasks[order[id]] if waiting[id].zero?
      end
    end
    sorted + (tasks - sorted)
  end

  private

  # Whether an iteration starts after a date (nil: none to wait for); an
  # iteration without a start date does.
  def starts_after?(iteration, date)
    date.nil? || iteration.start_date.nil? || iteration.start_date > date
  end

  # The predecessors of a task among the tasks with these ids.
  def predecessors_among(task, ids)
    predecessors(task).select { |predecessor| ids.include?(predecessor.id) }
  end

  # The ids of the tasks among them that come after each task, by its id.
  def successors_among(tasks, ids)
    tasks.each_with_object(Hash.new { |hash, id| hash[id] = [] }) do |task, by_id|
      predecessors_among(task, ids).each { |predecessor| by_id[predecessor.id] << task.id }
    end
  end
end
