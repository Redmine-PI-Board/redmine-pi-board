# frozen_string_literal: true

# The summary board of a PI: what the train has delivered, for
# stakeholders. The rows are the products, which are the projects of the PI's
# PI-Features; the columns are the PI's iterations on a time axis, each as wide
# as its dates. A PI-Feature stands in its product's row as soon as all its tasks
# are closed, in the iteration in which its last task was closed. A feature with
# no closed task is not shown. On request a partly done feature, with
# some but not all tasks closed, is shown too, in the iteration in which it is
# expected to be done (see #partly_in), and the rows can be narrowed to some
# products. The releases (PiBoardMilestones) are markers at their dates. Everything is
# read, nothing is written, and only issues the user may see are shown.
class PiBoardSummary
  # features: the entries of the project's row by iteration id.
  Row = Data.define(:project, :features)
  # A PI-Feature in a cell: closed of total tasks, done when all are closed.
  # note: nil, :not_planned (no open task has an iteration) or :later (an open
  # task is planned after the PI).
  Entry = Data.define(:feature, :closed, :total, :note) do
    def done? = closed == total
  end
  # offset: where the milestone's date lies in its iteration, in percent. A date after its end is at its end.
  Marker = Data.define(:milestone, :offset)

  attr_reader :selected_products

  # products: identifiers of the projects to show, none for all; unknown ones
  # are ignored. partly: also show partly done features.
  def initialize(context, pi, scope, user = User.current, products: [], partly: false)
    @context = context
    @pi = pi
    @scope = scope
    @user = user
    @selected_products = Array(products).map(&:to_s) & self.products.map(&:identifier)
    @partly = partly
  end

  def partly? = @partly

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

  # One row per shown product, by project name.
  def rows
    @rows ||= products.filter_map do |project|
      next if selected_products.any? && !selected_products.include?(project.identifier)

      Row.new(project: project, features: entries_of(project))
    end
  end

  # The releases in an iteration, each with its place in it.
  def markers(iteration)
    milestones.in_iteration(iteration).map do |milestone|
      offset = (milestone.date - iteration.start_date + 0.5) * 100 / days(iteration)
      Marker.new(milestone: milestone, offset: [offset.round(1), 100].min)
    end
  end

  private

  def features
    @features ||= PiBoardFeatures.new(@context, @pi, @scope, nil).pi_features.preload(:project, :priority, custom_values: :custom_field).to_a
  end

  def milestones
    @milestones ||= PiBoardMilestones.new(@context, @pi, @user)
  end

  # The project's done and, on request, partly done features by iteration id;
  # in a cell the done ones first, then by id.
  def entries_of(project)
    placed = features.filter_map { |feature| placed_entry(feature) if feature.project == project }
    placed.group_by(&:first).transform_values do |pairs|
      pairs.map(&:last).sort_by { |entry| [entry.done? ? 0 : 1, entry.feature.id] }
    end
  end

  # [iteration id, entry] of a done feature or, on request, a partly done one;
  # nil for a feature the summary does not show.
  def placed_entry(feature)
    tasks = tasks_by_feature.fetch(feature.id, [])
    closed = tasks.count { |done, _| done }
    place = closed == tasks.size ? done_in[feature.id] : (partly_in[feature.id] if partly?)
    [place.first, Entry.new(feature: feature, closed: closed, total: tasks.size, note: place.last)] if place
  end

  # [iteration id, nil] in which each done feature's last task was closed. A
  # feature counts as done when it has tasks and all of them are closed, also
  # tasks the user may not see. Its place follows the day of the last closing in
  # the user's time zone; a day outside the PI's iterations has no place.
  def done_in
    @done_in ||= tasks_by_feature.each_with_object({}) do |(feature_id, tasks), done|
      next unless tasks.all? { |closed, _| closed }

      last = tasks.filter_map { |_, closed_on| closed_on }.max
      day = last && @user.time_to_date(last)
      iteration = day && columns.find { |column| column.dates.cover?(day) }
      done[feature_id] = [iteration.id, nil] if iteration
    end
  end

  # [iteration id, note] of each partly done feature: at least one task closed
  # and one open, also counting tasks the user may not see. It is expected to be
  # done in the latest iteration of its open tasks. Without one it stands in the
  # last column as not planned; after the PI, in the last column as later; an
  # iteration before the PI (overdue) puts it in the first column.
  def partly_in
    return {} if columns.empty?

    @partly_in ||= begin
      ids = tasks_by_feature.filter_map { |id, tasks| id if tasks.map(&:first).uniq.size == 2 }
      open = Issue.open.where(parent_id: ids, tracker_id: @context.settings.task_tracker_ids).to_a
      @context.preload_custom_values(open)
      open.group_by(&:parent_id).transform_values { |tasks| expected_place(tasks) }
    end
  end

  def expected_place(tasks)
    latest = tasks.filter_map { |task| @context.iteration_of(task) }.max_by { |iteration| iteration.end_date&.jd || Float::INFINITY }
    return [columns.last.id, :not_planned] unless latest
    return [latest.id, nil] if columns.any? { |column| column.id == latest.id }
    return [columns.last.id, :later] if latest.end_date.nil? || latest.end_date > columns.last.end_date

    [columns.first.id, nil]
  end

  # [closed, closed_on] of every task of the features, by feature id.
  def tasks_by_feature
    @tasks_by_feature ||=
      Issue.joins(:status).where(parent_id: features.map(&:id), tracker_id: @context.settings.task_tracker_ids)
           .pluck(:parent_id, "#{IssueStatus.table_name}.is_closed", :closed_on)
           .group_by(&:first).transform_values { |rows| rows.map { |_, closed, closed_on| [closed, closed_on] } }
  end
end
