# frozen_string_literal: true

# Forecasts when the work in each person's lane will be done. For every person
# and iteration, the tasks are scheduled one after another in work order from
# the iteration's start date, on the days the person works. The forecast is
# only computed and shown: it never changes an issue's start or due date.
class PiBoardForecast
  # The first and the last day a task is worked on.
  Forecast = Data.define(:start_date, :end_date)

  # Finding: the task is forecast to end after the iteration it must end in
  # (limit): its own, or for a task that may overlap the next one.
  LateEnd = Data.define(:task, :end_date, :limit)

  # Finding: the task is forecast to start before the task it depends on is
  # forecast to end.
  EarlyStart = Data.define(:task, :start_date, :predecessor, :predecessor_end)

  # ponytail: a lane is scheduled at most this many days ahead; work forecast
  # to end later is shown as ending then. Raise it if PIs ever get that long.
  HORIZON = 366

  # Guards the day arithmetic against the rounding of float estimates (also
  # in PiBoardPlanner).
  EPSILON = 1e-6

  # tasks: the cards of the PI. Only cards with an estimate, an iteration that
  # has dates and an assignee on the board can be forecast. kept: the lanes as they
  # were scheduled last; a lane is scheduled again only when its cards changed.
  def initialize(context, tasks, capacities, dependencies, kept: PiBoardKept.new)
    @context = context
    @tasks = tasks
    @capacities = capacities
    @dependencies = dependencies
    @kept = kept
  end

  # The forecast of a card, or nil.
  def of(task)
    forecasts[task.id]
  end

  def findings
    @findings ||= late_ends + early_starts
  end

  def findings_of(task)
    (@findings_by_task ||= findings.group_by { |finding| finding.task.id }).fetch(task.id, PiBoardDependencies::NONE)
  end

  private

  def forecasts
    @forecasts ||= lanes.each_with_object({}) do |((person_id, iteration), tasks), forecasts|
      next unless iteration&.dates && people.key?(person_id)

      forecasts.update(@kept.piece([:schedule, person_id, iteration.id], tasks) { schedule(people[person_id], iteration, tasks) })
    end
  end

  # The cards of each person in each iteration.
  def lanes = @tasks.group_by { |task| [task.assigned_to_id, @context.iteration_of(task)] }
  def people = @people ||= @context.people.index_by(&:id)

  # Working day n of the lane offers the work from n * rate to (n + 1) * rate
  # days of effort; a task starts on the day its first bit of work falls on and
  # ends on the day of its last. The forecasts by issue number.
  def schedule(person, iteration, tasks)
    rate = rate(person, iteration)
    days = @context.absences.working_days(person, iteration.start_date..(iteration.start_date + HORIZON))
    return {} if rate.zero? || days.empty?

    done = 0.0
    @context.in_work_order(tasks).each_with_object({}) do |task, forecasts|
      effort = @context.load_of(task)
      next unless effort

      first = (done / rate + EPSILON).floor
      done += effort
      last = [(done / rate - EPSILON).ceil - 1, first].max
      forecasts[task.id] = Forecast.new(start_date: days[[first, days.size - 1].min],
                                        end_date: days[[last, days.size - 1].min])
    end
  end

  # The days of effort a person gets done per working day: their capacity for
  # the iteration spread over its working days, or one without a capacity.
  # Absent days are skipped by the schedule, so they are not taken off here.
  def rate(person, iteration)
    capacity = @capacities.of(person, iteration)
    week_days = @context.absences.week_days(iteration.dates).size
    capacity && week_days.positive? ? capacity / week_days : 1.0
  end

  def late_ends
    @tasks.filter_map do |task|
      forecast = of(task)
      limit = forecast && limit_of(task)
      LateEnd.new(task: task, end_date: forecast.end_date, limit: limit) if limit&.end_date && forecast.end_date > limit.end_date
    end
  end

  # The iteration a task must end in: its own, or the next one if it may
  # overlap. nil if that is unknown, which is no finding, as is a limit without a
  # due date.
  def limit_of(task)
    iteration = @context.iteration_of(task)
    @context.may_overlap?(task) ? @context.iteration_after(iteration) : iteration
  end

  # Across people and teams: wherever both ends of a dependency have a forecast.
  def early_starts
    @dependencies.all.filter_map do |dependency|
      forecast = of(dependency.dependent)
      before = of(dependency.predecessor)
      next unless forecast && before && forecast.start_date < before.end_date

      EarlyStart.new(task: dependency.dependent, start_date: forecast.start_date,
                     predecessor: dependency.predecessor, predecessor_end: before.end_date)
    end
  end
end
