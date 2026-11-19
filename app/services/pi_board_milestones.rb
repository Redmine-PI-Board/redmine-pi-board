# The milestones of a PI (PB-207): the releases the board shows above its teams. They are read from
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

  # The milestones in one iteration (a PiBoardContext::Iteration).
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

    versions.filter_map do |version|
      next unless types.include?(version.custom_field_value(field).to_s)

      iteration = @pi.iterations.find { |candidate| candidate.dates&.cover?(version.effective_date) }
      Milestone.new(version: version, iteration: iteration) if iteration
    end.sort_by { |milestone| [milestone.date, milestone.name] }
  end

  # The versions available to the board's project that the user may see and that have a due date.
  def versions
    Version.visible(@user).where(project_id: PiBoardScope.new(@context.project, @user).projects.select(:id))
           .where.not(effective_date: nil).preload(custom_values: :custom_field).to_a
  end
end
