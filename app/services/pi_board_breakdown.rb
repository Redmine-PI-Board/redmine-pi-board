# The breakdown of a PI-Feature (PB-306): the feature, its tasks and the sum of
# their estimates against the feature's own, so a gap shows at once. Only tasks
# the user may see are listed.
class PiBoardBreakdown
  attr_reader :feature

  def initialize(context, feature, scope)
    @context = context
    @feature = feature
    @scope = scope
  end

  # All tasks under the feature, open or closed, by issue number.
  def tasks
    @tasks ||= @scope.tasks.where(parent_id: @feature.id)
                     .preload(:status, :assigned_to, :fixed_version, :project, custom_values: :custom_field)
                     .order(:id).to_a
  end

  def sum_hours
    tasks.sum { |task| @context.estimate_of(task).to_f }
  end

  # The feature's own estimate in hours, or nil if it has none.
  def feature_hours
    value = @context.estimate_of(@feature)
    value if value.to_f.positive?
  end

  # What is not yet broken down (negative: more than the estimate), or nil
  # without a feature estimate.
  def gap_hours
    feature_hours && feature_hours - sum_hours
  end

  def iteration_name(task)
    @context.iteration_of(task)&.name || task.fixed_version&.name
  end
end
