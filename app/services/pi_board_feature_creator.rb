# frozen_string_literal: true

# The board's write path for features created for a PI: creates a Redmine issue as the
# acting user, so Redmine's permissions, validations and workflow rules apply as in its own form.
class PiBoardFeatureCreator
  include Redmine::I18n

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user, settings: context.settings)
  end

  # The feature tracker a feature can be created with in the project, or nil.
  def tracker_for(project)
    @context.feature_trackers.find { |tracker| @permissions.add_issue?(project, tracker) }
  end

  # Creates a feature with the PI field set to pi_name. days: the optional estimate.
  def create(project, subject, description, days, pi_name)
    return PiBoardIssueBuilder::Result.refused(l(:text_pi_board_feature_project_invalid)) unless project

    subject = subject.to_s.strip
    return PiBoardIssueBuilder::Result.refused(l(:text_pi_board_feature_subject_missing)) if subject.empty?

    estimate = estimate_attributes(days)
    return PiBoardIssueBuilder::Result.refused(estimate_error) unless estimate

    tracker = tracker_for(project)
    return PiBoardIssueBuilder::Result.refused(l(:text_pi_board_feature_no_tracker)) unless tracker
    return PiBoardIssueBuilder::Result.refused(l(:text_pi_board_feature_no_estimate)) if estimate.key?('estimated_hours') && !estimated_time?(tracker)

    attributes = { 'subject' => subject, 'description' => description.to_s }
                 .deep_merge(@context.pi_attributes(pi_name) || {}).deep_merge(estimate)
    issue = PiBoardIssueBuilder.build(project: project, tracker: tracker, user: @user, attributes: attributes)
    # Redmine silently skips attributes the user may not set: do not create a feature without them.
    return PiBoardIssueBuilder::Result.refused(l(:text_pi_board_feature_forbidden)) unless complete?(issue, pi_name, estimate)
    return PiBoardIssueBuilder::Result.created(issue) if issue.save

    PiBoardIssueBuilder::Result.refused(issue.errors.full_messages)
  end

  private

  # The attributes for the estimate in days: none for an empty text, nil for an invalid one. It goes
  # into the feature estimate field if one is set, otherwise into the estimated time. An
  # integer field takes whole days only, written without decimals as Redmine expects.
  def estimate_attributes(text)
    return {} if text.to_s.strip.empty?

    days = PiBoardDays.parse(text)
    return unless days&.positive?

    field = estimate_field
    return @context.estimate_attributes(days) unless field
    return if integer_field? && days != days.round

    { 'custom_field_values' => { field.id.to_s => integer_field? ? days.round.to_s : days.to_s } }
  end

  def estimate_error
    integer_field? ? l(:text_pi_board_feature_days_whole, field: estimate_field.name) : l(:text_pi_board_feature_days_invalid)
  end

  def estimate_field = @context.settings.feature_estimate_field

  def integer_field? = estimate_field&.field_format == 'int'

  # Without a feature estimate field the estimate is the estimated time, which a tracker can turn off.
  def estimated_time?(tracker)
    tracker.disabled_core_fields.exclude?('estimated_hours')
  end

  def complete?(issue, pi_name, estimate)
    return false unless @context.pi_of(issue) == pi_name
    return true if estimate.empty?

    @context.feature_estimate_of(issue).to_f.positive?
  end
end
