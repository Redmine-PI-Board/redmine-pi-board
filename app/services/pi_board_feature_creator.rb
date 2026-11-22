# frozen_string_literal: true

# The board's write path for features created for a PI (PB-402): creates a Redmine issue as the
# acting user, so Redmine's permissions, validations and workflow rules apply as in its own form.
class PiBoardFeatureCreator
  include Redmine::I18n

  # The estimate is typed in days: a number with a decimal point or comma, or nothing.
  DAYS = /\A\d+(?:[.,]\d+)?\z/

  Result = Data.define(:issue, :errors)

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
    return failure(l(:text_pi_board_feature_project_invalid)) unless project

    subject = subject.to_s.strip
    return failure(l(:text_pi_board_feature_subject_missing)) if subject.empty?

    estimate = estimate_attributes(days)
    return failure(l(:text_pi_board_feature_days_invalid)) unless estimate

    tracker = tracker_for(project)
    return failure(l(:text_pi_board_feature_no_tracker)) unless tracker

    issue = build(project, tracker, { 'subject' => subject, 'description' => description.to_s }
                                      .deep_merge(@context.pi_attributes(pi_name) || {}).deep_merge(estimate))
    # Redmine silently skips attributes the user may not set: do not create a feature without them.
    return failure(l(:text_pi_board_feature_forbidden)) unless complete?(issue, pi_name, estimate)
    return Result.new(issue: issue, errors: []) if issue.save

    Result.new(issue: nil, errors: issue.errors.full_messages)
  end

  private

  # The attributes for the estimate in days: none for an empty text, nil for an invalid one. It goes
  # into the feature estimate field if one is set (PB-108), otherwise into the estimated time.
  def estimate_attributes(text)
    text = text.to_s.strip
    return {} if text.empty?
    return unless text.match?(DAYS)

    days = text.tr(',', '.').to_f
    return unless days.positive?

    field = @context.settings.feature_estimate_field
    field ? { 'custom_field_values' => { field.id.to_s => days.to_s } } : @context.estimate_attributes(days)
  end

  def complete?(issue, pi_name, estimate)
    return false unless @context.pi_of(issue) == pi_name
    return true if estimate.empty?

    @context.feature_estimate_of(issue).to_f.positive?
  end

  def build(project, tracker, attributes)
    issue = Issue.new
    issue.project = project
    issue.tracker = tracker
    issue.author = @user
    issue.status = tracker.default_status
    issue.priority = IssuePriority.default || IssuePriority.active.first
    issue.public_send(:safe_attributes=, attributes, @user)
    issue
  end

  def failure(message)
    Result.new(issue: nil, errors: [message])
  end
end
