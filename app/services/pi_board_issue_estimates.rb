# frozen_string_literal: true

# The estimates on Redmine's own page and form of an issue, in days as on the board: the estimated time and the
# remaining estimate. The unit depends on the issue's project and not on who looks at it, so everybody speaks of the
# same number. Redmine keeps hours, and hours are all it is ever sent.
class PiBoardIssueEstimates
  # A field of the issue form that takes days: the id of Redmine's own field, the hours in it and the days, as texts.
  FormField = Data.define(:id, :hours, :days)

  class << self
    # Nil for a project that no board covers: Redmine's page and form stay as they are there.
    def for(project)
      new(project) if project && PiBoardScope.boards_for([project.id]).any?
    end

    # What an input for days takes, for its pattern attribute: the numbers the board takes, with spaces around them.
    def pattern
      "\\s*#{PiBoardDays::FORMAT.source.delete_prefix('\A').delete_suffix('\z')}\\s*"
    end
  end

  delegate :hours_per_day, to: :settings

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
    custom_field.present? && custom_field == settings.remaining_estimate_field
  end

  # The estimates that the user may change in the form of the issue.
  def form_fields(issue)
    remaining = issue.editable_custom_field_values.find { |value| field?(value.custom_field) }
    [(form_field('issue_estimated_hours', issue.estimated_hours) if issue.safe_attribute?('estimated_hours')),
     (form_field("issue_custom_field_values_#{remaining.custom_field_id}", remaining.value) if remaining)].compact
  end

  private

  def settings = @context.settings

  def to_days(hours)
    @context.to_days(Float(hours, exception: false))
  end

  # Nil for a value that is no number: it stays in Redmine's own field, where the user sees it.
  def form_field(id, hours)
    days = to_days(hours)
    FormField.new(id: id, hours: hours.to_s, days: (input_text(days) if days)) if days || hours.blank?
  end

  # A number of days as the input takes it. The decimal sign of the user's language is a point or a comma, except in
  # Persian, whose own sign neither the board nor Redmine can read.
  def input_text(days)
    ActiveSupport::NumberHelper.number_to_rounded(days, precision: 2, strip_insignificant_zeros: true).tr('٫', '.')
  end
end
