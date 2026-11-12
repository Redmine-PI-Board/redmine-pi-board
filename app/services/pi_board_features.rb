# The PI-Features panel of a board (PB-401): the features planned for the PI,
# and the features of other PIs that have tasks on this PI's board (spillovers).
# The tasks of a feature are the ones the board shows, so the panel never
# promises more than the board has.
class PiBoardFeatures
  Entry = Data.define(:issue, :pi_name, :spillover, :task_ids, :estimate, :color) do
    def task_count = task_ids.size
  end

  def initialize(context, pi, scope, grid)
    @context = context
    @pi = pi
    @scope = scope
    @grid = grid
  end

  # The features of the PI first, then the spillovers, each by issue number.
  def entries
    @entries ||= build_entries
  end

  private

  def build_entries
    tasks_by_feature = board_tasks.select(&:parent_id).group_by(&:parent_id)
    planned = pi_features.to_a
    spillovers = spillover_features(tasks_by_feature.keys - planned.map(&:id))
    spilled = spillovers.to_set(&:id)
    @context.in_work_order(planned + spillovers).map do |feature|
      spillover = spilled.include?(feature.id)
      tasks = tasks_by_feature.fetch(feature.id, [])
      Entry.new(issue: feature, pi_name: @context.pi_of(feature), spillover: spillover,
                task_ids: tasks.map(&:id), estimate: tasks.sum { |task| @context.estimate_of(task).to_f },
                color: color_of(feature))
    end
  end

  # Every card of the board, once: the iterations' and the PI backlog's, and
  # the expected spillovers of the previous PI (PB-704).
  def board_tasks
    @grid.all_cards + @grid.expected_spillovers
  end

  # The features whose PI field names this PI (with a PI year field: the year
  # and the number), as far as the user may see them.
  def pi_features
    fields = @context.pi_attributes(@pi.name)&.fetch('custom_field_values', nil)
    return @scope.features.none if fields.blank?

    fields.reduce(@scope.features) do |features, (field_id, value)|
      features.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                    .select(:customized_id))
    end.preload(:priority, custom_values: :custom_field)
  end

  def spillover_features(ids)
    return [] if ids.empty?

    @scope.features.where(id: ids).preload(:priority, custom_values: :custom_field).to_a
  end

  # A stable color per feature: the hue follows the issue number.
  def color_of(feature)
    "hsl(#{(feature.id * 47) % 360}, 55%, 42%)"
  end
end
