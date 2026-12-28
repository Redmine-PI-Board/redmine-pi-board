# frozen_string_literal: true

# The PI-Features panel of a board: the features planned for the PI,
# and the features of other PIs that have tasks on this PI's board (spillovers).
# The tasks of a feature are the ones the board shows, so the panel never
# promises more than the board has.
class PiBoardFeatures
  # Clearly distinguishable colors for the PI-Features. A feature takes one by its issue
  # number, so its color is the same in every session and for every user and is stored nowhere.
  # Consecutive issue numbers get different colors; with more features than colors, colors repeat.
  # Neither grey (the neutral color of a task without a PI-Feature) nor red (the warnings) is in it.
  PALETTE = %w[#1f77b4 #ff7f0e #2ca02c #9467bd #8c564b #e377c2 #17becf #bcbd22].freeze

  def self.color_for(feature_id)
    PALETTE[feature_id % PALETTE.size]
  end

  # task_ids, estimate: of its tasks on the board. tasks: all of them, for its breakdown (with a snapshot).
  Entry = Data.define(:issue, :pi_name, :spillover, :task_ids, :estimate, :color, :unplanned_count, :tasks) do
    def task_count = task_ids.size

    # How far the feature is planned: :none without tasks, :partly
    # while some of its tasks have no iteration, :planned otherwise.
    def planned_state
      return :none if task_ids.empty?

      unplanned_count.positive? ? :partly : :planned
    end
  end

  # The features whose PI field names a PI (with a PI year field: the year
  # and the number), as far as the user may see them.
  def self.planned_for(context, pi, scope)
    fields = context.pi_attributes(pi.name)&.fetch('custom_field_values', nil)
    return scope.features.none if fields.blank?

    fields.reduce(scope.features) do |features, (field_id, value)|
      features.where(id: CustomValue.where(customized_type: 'Issue', custom_field_id: field_id, value: value)
                                    .select(:customized_id))
    end
  end

  # snapshot: where the features are, so nothing is read.
  def initialize(context, pi, scope, grid, snapshot: nil)
    @context = context
    @pi = pi
    @scope = scope
    @grid = grid
    @snapshot = snapshot
  end

  # The features of the PI first, then the spillovers, each by issue number.
  def entries
    @entries ||= build_entries
  end

  # The features of this PI, also for the summary board, which needs them without a grid.
  def pi_features = self.class.planned_for(@context, @pi, @scope)

  private

  def build_entries
    tasks_by_feature = board_tasks.select(&:parent_id).group_by(&:parent_id)
    planned = planned_features
    spillovers = features_with(tasks_by_feature.keys - planned.map(&:id)).to_set
    unplanned = @grid.backlog_cards.to_set(&:id)
    @context.in_work_order(planned + spillovers.to_a).map do |feature|
      tasks = tasks_by_feature.fetch(feature.id, [])
      Entry.new(issue: feature, pi_name: @context.pi_of(feature), spillover: spillovers.include?(feature), color: color_of(feature),
                **sums_of(tasks), unplanned_count: tasks.count { |task| unplanned.include?(task.id) }, tasks: @snapshot&.tasks_of(feature.id))
    end
  end

  def planned_features
    @snapshot ? @snapshot.features.values.select { |feature| @snapshot.planned?(feature.id) } : loaded(pi_features)
  end

  def features_with(ids)
    @snapshot ? ids.filter_map { |id| @snapshot.features[id] } : loaded(@scope.features.where(id: ids))
  end

  def sums_of(tasks) = { task_ids: tasks.map(&:id).sort, estimate: tasks.sum { |task| @context.estimate_of(task).to_f } }

  # Every card of the board, once: the iterations' and the PI backlog's, and
  # the expected spillovers of the previous PI.
  def board_tasks
    @grid.all_cards + @grid.expected_spillovers
  end

  # These features with what the panel, the cards and the PI backlog read of them.
  def loaded(features)
    PiBoardVersion.with(features).preload(:project, :priority).to_a.tap { |loaded| @context.preload_custom_values(loaded) }
  end

  # The color of a feature: stable, and the same on its cards and in the panel.
  def color_of(feature)
    self.class.color_for(feature.id)
  end
end
