# frozen_string_literal: true

# The PI-Features panel of a board (PB-401): the features planned for the PI,
# and the features of other PIs that have tasks on this PI's board (spillovers).
# The tasks of a feature are the ones the board shows, so the panel never
# promises more than the board has.
class PiBoardFeatures
  # Clearly distinguishable colors for the PI-Features (PB-203). A feature takes one by its issue
  # number, so its color is the same in every session and for every user and is stored nowhere.
  # Consecutive issue numbers get different colors; with more features than colors, colors repeat.
  # Neither grey (the neutral color of a task without a PI-Feature) nor red (the warnings) is in it.
  PALETTE = %w[#1f77b4 #ff7f0e #2ca02c #9467bd #8c564b #e377c2 #17becf #bcbd22].freeze

  def self.color_for(feature_id)
    PALETTE[feature_id % PALETTE.size]
  end

  Entry = Data.define(:issue, :pi_name, :spillover, :task_ids, :estimate, :color, :unplanned_count) do
    def task_count = task_ids.size

    # How far the feature is planned (PB-407): :none without tasks, :partly
    # while some of its tasks have no iteration, :planned otherwise.
    def planned_state
      return :none if task_ids.empty?

      unplanned_count.positive? ? :partly : :planned
    end
  end

  attr_reader :grid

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

  # The features whose PI field names this PI (with a PI year field: the year
  # and the number), as far as the user may see them. Also used by the summary
  # board (PB-210), which needs them without a grid.
  def pi_features
    fields = @context.pi_attributes(@pi.name)&.fetch('custom_field_values', nil)
    return @scope.features.none if fields.blank?

    fields.reduce(@scope.features) do |features, (field_id, value)|
      features.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                    .select(:customized_id))
    end.preload(:project, :priority, custom_values: :custom_field)
  end

  private

  def build_entries
    tasks_by_feature = board_tasks.select(&:parent_id).group_by(&:parent_id)
    planned = pi_features.to_a
    spillovers = spillover_features(tasks_by_feature.keys - planned.map(&:id))
    spilled = spillovers.to_set(&:id)
    unplanned = @grid.backlog_cards.to_set(&:id)
    @context.in_work_order(planned + spillovers).map do |feature|
      spillover = spilled.include?(feature.id)
      tasks = tasks_by_feature.fetch(feature.id, [])
      Entry.new(issue: feature, pi_name: @context.pi_of(feature), spillover: spillover,
                task_ids: tasks.map(&:id).sort, estimate: tasks.sum { |task| @context.estimate_of(task).to_f },
                color: color_of(feature), unplanned_count: tasks.count { |task| unplanned.include?(task.id) })
    end
  end

  # Every card of the board, once: the iterations' and the PI backlog's, and
  # the expected spillovers of the previous PI (PB-704).
  def board_tasks
    @grid.all_cards + @grid.expected_spillovers
  end

  def spillover_features(ids)
    return [] if ids.empty?

    @scope.features.where(id: ids).preload(:project, :priority, custom_values: :custom_field).to_a
  end

  # The color of a feature: stable, and the same on its cards and in the panel (PB-203).
  def color_of(feature)
    self.class.color_for(feature.id)
  end
end
