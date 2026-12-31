# frozen_string_literal: true

# The PI summary: the planned and the completed PI-Features of a PI, for stakeholders. The rows are the products, which
# are the projects of the PI-Features; the columns are the PI's iterations on a time axis, each as wide as its dates.
# A completed feature stands in the iteration in which its last task was closed, a planned one in the last iteration of
# its open tasks. One that has no such iteration is shown apart (#outside?), so that it does not vanish. The releases
# (PiBoardMilestones) are markers at their dates. Everything is read, nothing is written, and only issues the user may
# see are shown.
class PiBoardSummary
  # features: the entries of the project's row by iteration id, nil for those outside the iterations.
  Row = Data.define(:project, :features)
  # A PI-Feature in a cell. state: :planned or :completed. closed, total: of its tasks. iteration_id: its column, nil
  # outside the iterations. done_on: the day a completed feature was done, nil if nobody knows. last_iteration: where the
  # tasks of a planned one end, also outside the PI, nil without any. unplanned: how many of these tasks have no iteration.
  Entry = Data.define(:feature, :state, :closed, :total, :iteration_id, :done_on, :last_iteration, :unplanned) do
    def initialize(done_on: nil, last_iteration: nil, unplanned: 0, **) = super

    def completed? = state == :completed
  end
  # offset: where the milestone's date lies in its iteration, in percent. A date after its end is at its end.
  Marker = Data.define(:milestone, :offset) do
    # Whether the release has happened: its version is closed. A locked one only takes no more issues.
    def achieved? = milestone.version.closed?
  end

  attr_reader :selected_products

  # products: identifiers of the projects to show, none for all; unknown ones are ignored.
  def initialize(context, pi, scope, user = User.current, products: [])
    @context = context
    @pi = pi
    @scope = scope
    @user = user
    @selected_products = Array(products).map(&:to_s) & self.products.map(&:identifier)
  end

  # Every product of the PI, by name: the projects of its PI-Features.
  def products
    @products ||= features.map(&:project).uniq.sort_by { |project| project.name.downcase }
  end

  # The iterations with dates; without dates an iteration has no place on a time axis.
  def columns
    @columns ||= @pi.iterations.select(&:dates)
  end

  # The width of an iteration on the time axis: its number of days.
  def days(iteration)
    iteration.dates.count
  end

  # One row per shown product, by project name; in a cell the completed features first, then by issue number.
  def rows
    @rows ||= shown_products.map do |project|
      entries = features_of(project).filter_map { |feature| entry_of(feature) }
      Row.new(project: project, features: entries.sort_by { |entry| [entry.completed? ? 0 : 1, entry.feature.id] }.group_by(&:iteration_id))
    end
  end

  # Whether a feature has no place in the iterations, so that it needs a column of its own.
  def outside? = rows.any? { |row| row.features.key?(nil) }

  # The features of the shown products that are left out because of their status.
  def left_out = shown_products.flat_map { |project| features_of(project) }.reject { |feature| state_of(feature) }

  # The releases in an iteration, each with its place in it.
  def markers(iteration)
    milestones.in_iteration(iteration).map do |milestone|
      offset = (milestone.date - iteration.start_date + 0.5) * 100 / days(iteration)
      Marker.new(milestone: milestone, offset: [offset.round(1), 100].min)
    end
  end

  private

  def features
    @features ||= PiBoardFeatures.new(@context, @pi, @scope, nil).pi_features.preload(:project, :status).to_a
  end

  def features_of(project) = features.select { |feature| feature.project == project }

  def shown_products
    selected_products.empty? ? products : products.select { |project| selected_products.include?(project.identifier) }
  end

  def milestones
    @milestones ||= PiBoardMilestones.new(@context, @pi, @user)
  end

  def entry_of(feature)
    state = state_of(feature)
    return unless state

    tasks = tasks_of(feature)
    closed, open = tasks.partition(&:closed?)
    place = state == :completed ? completed_place(feature, closed) : planned_place(open.presence || tasks)
    Entry.new(feature: feature, state: state, closed: closed.size, total: tasks.size, **place)
  end

  # :planned, :completed or nil, which is not shown. What the administrator chose for the feature's status decides alone.
  # Without a choice, a feature is completed as soon as it or all its tasks are closed, and planned until then.
  def state_of(feature)
    chosen = @context.settings.feature_states[feature.status_id.to_s]
    return (chosen.to_sym unless chosen == 'hidden') if chosen

    tasks = tasks_of(feature)
    feature.closed? || (tasks.any? && tasks.all?(&:closed?)) ? :completed : :planned
  end

  # In the iteration of the day, in the user's time zone, on which the last task was closed. Without a closed task, on
  # which the feature was closed.
  def completed_place(feature, closed_tasks)
    time = closed_tasks.filter_map(&:closed_on).max || (feature.closed_on if feature.closed?)
    day = time && @user.time_to_date(time)
    { done_on: day, iteration_id: day && @pi.iteration_on(day)&.id }
  end

  def planned_place(tasks)
    iterations = tasks.filter_map { |task| @context.iteration_of(task) }
    last = iterations.max_by { |iteration| @context.iteration_position(iteration) }
    { last_iteration: last, iteration_id: (last.id if columns.include?(last)), unplanned: tasks.size - iterations.size }
  end

  # A feature's tasks, also those the user may not see: whether it is completed, and when, is the same for everybody.
  def tasks_of(feature) = tasks_by_feature.fetch(feature.id, [])

  def tasks_by_feature
    @tasks_by_feature ||= begin
      tasks = Issue.where(parent_id: features.map(&:id), tracker_id: @context.settings.task_tracker_ids).preload(:status, :project).to_a
      @context.preload_custom_values(tasks)
      tasks.group_by(&:parent_id)
    end
  end
end
