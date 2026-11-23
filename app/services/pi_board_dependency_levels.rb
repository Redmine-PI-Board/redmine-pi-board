# The three levels of dependency warnings (PB-608), the same for cards, lines and
# the plan check:
# - red: the dependent task is planned in an earlier iteration than its
#   predecessor, or is forecast to start before its predecessor ends;
# - orange: both are in the same iteration and the order is not violated, also
#   for two tasks of the same person that are in order and fit the iteration;
# - blue: the predecessor is planned in an earlier iteration and nothing is
#   violated.
# A dependency with an end that has no iteration has no level.
class PiBoardDependencyLevels
  LEVELS = %i[red orange blue].freeze

  def initialize(dependencies, forecast)
    @dependencies = dependencies
    @forecast = forecast
  end

  # :red, :orange, :blue or nil.
  def of(dependency)
    return :red if early_start(dependency)

    { wrong: :red, same: :orange, fine: :blue }[@dependencies.order_of(dependency)]
  end

  # The forecast finding that makes a dependency red although its iterations
  # are in order, or nil.
  def early_start(dependency)
    early_starts[[dependency.predecessor.id, dependency.dependent.id]]
  end

  # Whether the dependent task is planned in an earlier iteration than its predecessor.
  def wrong_order?(dependency)
    @dependencies.order_of(dependency) == :wrong
  end

  # The red and the orange dependencies, red first: those the plan check lists.
  def flagged
    @flagged ||= @dependencies.all.filter_map { |dependency| [dependency, of(dependency)] if %i[red orange].include?(of(dependency)) }
                              .sort_by { |_, level| LEVELS.index(level) }
  end

  # The red and orange dependencies a card is part of, as predecessor or as
  # dependent task: [dependency, level] pairs.
  def flagged_of(task)
    flagged.select { |dependency, _| [dependency.predecessor.id, dependency.dependent.id].include?(task.id) }
  end

  private

  def early_starts
    @early_starts ||= @forecast.findings.grep(PiBoardForecast::EarlyStart)
                               .to_h { |finding| [[finding.predecessor.id, finding.task.id], finding] }
  end
end
