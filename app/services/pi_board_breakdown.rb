# frozen_string_literal: true

# The breakdown of a PI-Feature: the sum of the estimates of its tasks against
# the feature's own, so a gap shows at once.
class PiBoardBreakdown
  # tasks: every task of the feature that the user may see, open or closed.
  def initialize(context, feature, tasks)
    @context = context
    @feature = feature
    @tasks = tasks
  end

  # The sum of the task estimates in days.
  def sum_days
    PiBoardDays.sum(@tasks.map { |task| @context.estimate_of(task) })
  end

  # The feature's own estimate in days, or nil if it has none.
  def feature_days
    value = @context.feature_estimate_of(@feature)
    value if value.to_f.positive?
  end

  # What is not yet broken down in days (negative: more than the estimate), or
  # nil without a feature estimate.
  def gap_days
    feature_days && PiBoardDays.sum([feature_days, -sum_days])
  end

  # How the tasks stand against the feature's estimate, to a hundredth of a day: :open (some
  # left to break down), :over (more than the estimate) or :ok; nil without a feature estimate.
  def gap_state
    gap = gap_days
    return unless gap

    if gap > 0.005 then :open
    elsif gap < -0.005 then :over
    else :ok
    end
  end
end
