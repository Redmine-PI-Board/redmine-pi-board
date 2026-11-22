# frozen_string_literal: true

# The summary board of a PI (PB-210): what the train has delivered, for
# stakeholders. The rows are the products, which are the projects of the PI's
# PI-Features; the columns are the PI's iterations on a time axis, each as wide
# as its dates. A PI-Feature stands in its product's row as soon as all its tasks
# are closed, in the iteration in which its last task was closed. A feature with
# no closed task is not shown, and a partly done one is left to PB-211. The
# releases of PB-207 are markers at their dates. Everything is read, nothing is
# written, and only issues the user may see are shown.
class PiBoardSummary
  # features: the done PI-Features of the project by iteration id.
  Row = Data.define(:project, :features)
  # offset: where the milestone's date lies in its iteration, in percent.
  Marker = Data.define(:milestone, :offset)

  def initialize(context, pi, scope, user = User.current)
    @context = context
    @pi = pi
    @scope = scope
    @user = user
  end

  # The iterations with dates; without dates an iteration has no place on a time axis.
  def columns
    @columns ||= @pi.iterations.select(&:dates)
  end

  # The width of an iteration on the time axis: its number of days.
  def days(iteration)
    iteration.dates.count
  end

  # One row per project with a PI-Feature of the PI, by project name.
  def rows
    @rows ||= features.group_by(&:project).sort_by { |project, _| project.name.downcase }.map do |project, list|
      Row.new(project: project,
              features: list.filter_map { |feature| [done_in[feature.id], feature] if done_in[feature.id] }
                            .group_by(&:first).transform_values { |pairs| pairs.map(&:last).sort_by(&:id) })
    end
  end

  # The releases in an iteration, each with its place in it.
  def markers(iteration)
    milestones.in_iteration(iteration).map do |milestone|
      Marker.new(milestone: milestone,
                 offset: ((milestone.date - iteration.start_date + 0.5) * 100 / days(iteration)).round(1))
    end
  end

  private

  def features
    @features ||= PiBoardFeatures.new(@context, @pi, @scope, nil).pi_features.preload(:project).to_a
  end

  def milestones
    @milestones ||= PiBoardMilestones.new(@context, @pi, @user)
  end

  # The iteration id in which each done feature's last task was closed. A
  # feature counts as done when it has tasks and all of them are closed, also
  # tasks the user may not see. Its place follows the day of the last closing in
  # the user's time zone; a day outside the PI's iterations has no place.
  def done_in
    @done_in ||= tasks_by_feature.each_with_object({}) do |(feature_id, tasks), done|
      next unless tasks.all? { |closed, _| closed }

      last = tasks.filter_map { |_, closed_on| closed_on }.max
      day = last && @user.time_to_date(last)
      iteration = day && columns.find { |column| column.dates.cover?(day) }
      done[feature_id] = iteration.id if iteration
    end
  end

  # [closed, closed_on] of every task of the features, by feature id.
  def tasks_by_feature
    Issue.joins(:status).where(parent_id: features.map(&:id), tracker_id: @context.settings.task_tracker_ids)
         .pluck(:parent_id, "#{IssueStatus.table_name}.is_closed", :closed_on)
         .group_by(&:first).transform_values { |rows| rows.map { |_, closed, closed_on| [closed, closed_on] } }
  end
end
