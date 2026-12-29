# frozen_string_literal: true

# The estimates on Redmine's own page of an issue, in days as on the board: the estimated time and the remaining
# estimate. The unit depends on the issue's project and not on who looks at it, so everybody speaks of the same number.
class PiBoardIssueEstimates
  # Nil for a project that no board covers: Redmine's page stays as it is there.
  def self.for(project)
    new(project) if project && PiBoardScope.boards_for([project.id]).any?
  end

  def initialize(project)
    @context = PiBoardContext.new(project)
    @texts = PiBoardTexts.new(@context)
  end

  # Hours in days with the unit, written as on the board, e.g. "0.5 d"; nil if there are none.
  def days(hours)
    days = to_days(hours)
    @texts.days(days) if days
  end

  # Whether a custom field holds an estimate in hours. The estimate of a PI-Feature is in days already.
  def field?(custom_field)
    custom_field.present? && custom_field == @context.settings.remaining_estimate_field
  end

  private

  def to_days(hours)
    @context.to_days(Float(hours, exception: false))
  end
end
