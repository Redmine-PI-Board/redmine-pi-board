# frozen_string_literal: true

# The milestones of a PI: the releases the board shows above its teams. They are read from
# the versions, so no date is kept twice: a version is a milestone if its release type field holds one
# of the configured release types and it has a due date. It stands in the iteration whose dates contain
# that date. The board only reads the versions and never changes them.
class PiBoardMilestones
  Milestone = Data.define(:version, :iteration) do
    def name = version.name
    def date = version.effective_date
  end

  def initialize(context, pi, user = User.current)
    @context = context
    @pi = pi
    @user = user
  end

  # The milestones in the PI, by date and name.
  def all
    @all ||= build
  end

  def any? = all.any?

  # The milestones in one iteration (a PiBoardCalendar::Iteration).
  def in_iteration(iteration)
    all.select { |milestone| milestone.iteration.id == iteration.id }
  end

  # Changes when a milestone is added, removed or changed, for the board's change stamp.
  def stamp
    all.map { |milestone| [milestone.version.id, milestone.version.updated_on.to_f] }
  end

  private

  def build
    settings = @context.settings
    field = settings.release_type_field
    types = settings.release_types
    return [] if field.nil? || types.empty?

    milestones = versions.filter_map do |version|
      next unless release?(version, field, types)

      iteration = @pi.iterations.find { |candidate| candidate.dates&.cover?(version.effective_date) }
      Milestone.new(version: version, iteration: iteration) if iteration
    end
    milestones.sort_by { |milestone| [milestone.date, milestone.name] }
  end

  # Whether the version's release type is one of the types, read from its
  # preloaded custom values. A version shows its fields to the roles of its own project.
  def release?(version, field, types)
    @context.shown?(field, version.project) && version.custom_values.any? { |value| value.custom_field_id == field.id && types.include?(value.value) }
  end

  # The versions the user may see that have a due date: those the board's project can use, also
  # shared from a parent project or system-wide like the iterations, and those of its subprojects.
  def versions
    project = @context.project
    scope = PiBoardScope.new(project, @user, settings: @context.settings)
    ids = project.shared_versions.ids | Version.where(project_id: scope.projects.select(:id)).ids
    Version.visible(@user).where(id: ids).where.not(effective_date: nil).preload(:project, :custom_values).to_a
  end
end
