# frozen_string_literal: true

# Load against capacity in the iterations of one PI, in days: per team cell
# when teams are the rows, per person and per team header when people are. Each
# is worked out once: the board's cells and the plan check ask for the same.
class PiBoardLoads
  # days is the load, capacity nil if none is set, unestimated the number of
  # tasks that count for nothing because they have no estimate, expected whether
  # a capacity should be set.
  Load = Data.define(:days, :capacity, :unestimated, :expected) do
    def initialize(days:, capacity:, unestimated:, expected: false) = super

    # Where there is no capacity at all, a task is too much even without an estimate.
    def over? = !capacity.nil? && (days > capacity || (capacity.zero? && unestimated.positive?))

    # Work without the capacity to compare it with: nobody can tell whether it fits.
    def unset? = capacity.nil? && expected && (days.positive? || unestimated.positive?)
  end

  # tasks: the cards of the PI. Cards without an iteration carry no load.
  def initialize(context, tasks, capacities)
    @context = context
    @tasks = tasks
    @capacities = capacities
    @loads = {}
  end

  # Teams as rows: the cards of the team's cell (nil: "No team") against the
  # capacity of the team's people.
  def of_team(team, iteration)
    @loads[[:team, team, iteration.id]] ||=
      of_tasks(by_team.fetch([team, iteration.id], []), capacity: @capacities.of_team(team, iteration))
  end

  # People as rows: the cards assigned to the person against their capacity
  # after absences.
  def of_person(user, iteration)
    @loads[[:person, user.id, iteration.id]] ||=
      of_tasks(by_assignee.fetch([user.id, iteration.id], []), capacity: @capacities.available(user, iteration), expected: capacities?)
  end

  # People as rows, the header of a team (nil: "No team"): the cards in the
  # lanes below it, which are those of its people and the team's cards that
  # are assigned to nobody on the board.
  def of_team_lanes(team, iteration)
    @loads[[:lanes, team, iteration.id]] ||=
      of_tasks(by_lane_team.fetch([team, iteration.id], []), capacity: @capacities.of_team(team, iteration))
  end

  # The load of any set of cards, e.g. an "Unassigned" lane.
  def of_tasks(tasks, capacity: nil, expected: false)
    days = tasks.map { |task| @context.load_of(task) }
    Load.new(days: PiBoardDays.sum(days), capacity: capacity, unestimated: days.count(&:nil?), expected: expected)
  end

  private

  # Where nobody has a capacity, the PI is planned without, and none is missing.
  def capacities?
    @any_capacity = @capacities.any? if @any_capacity.nil?
    @any_capacity
  end

  def by_team
    @by_team ||= planned.group_by { |task, iteration| [@context.team_for(task), iteration.id] }
                        .transform_values { |pairs| pairs.map(&:first) }
  end

  def by_assignee
    @by_assignee ||= planned.group_by { |task, iteration| [task.assigned_to_id, iteration.id] }
                            .transform_values { |pairs| pairs.map(&:first) }
  end

  def by_lane_team
    @by_lane_team ||= planned.group_by { |task, iteration| [lane_team(task), iteration.id] }
                             .transform_values { |pairs| pairs.map(&:first) }
  end

  # The team under whose header a card is shown with people as rows.
  def lane_team(task)
    person = people[task.assigned_to_id]
    person ? @context.team_of(person) : @context.team_for(task)
  end

  def people
    @people ||= @context.people.index_by(&:id)
  end

  # [task, iteration] of every card that has an iteration.
  def planned
    @planned ||= @tasks.filter_map do |task|
      iteration = @context.iteration_of(task)
      [task, iteration] if iteration
    end
  end
end
