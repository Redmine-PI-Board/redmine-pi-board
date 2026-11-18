# The board's write path for tasks created in the breakdown (PB-306): creates a
# Redmine issue as the acting user, so Redmine's permissions, validations and
# workflow rules apply as in its own issue form.
class PiBoardTaskCreator
  include Redmine::I18n

  # The estimate is typed in days: a number with a decimal point or comma.
  DAYS = /\A\d+(?:[.,]\d+)?\z/

  # issue: the created issue, nil on failure. errors: messages. prefill: attributes
  # for Redmine's full "New issue" form when Redmine's validation refused the task.
  Result = Data.define(:issue, :errors, :prefill)

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user)
  end

  # The task trackers that can be used below the feature: the configured ones the
  # user may create issues of in the feature's project (PiBoardPermissions#add_issue?).
  def trackers(feature)
    @context.task_trackers.select { |tracker| @permissions.add_issue?(feature.project, tracker) }
  end

  # Creates a task under the feature from its name and its estimate in days, typed in
  # separate fields (PB-308): the estimate is not read from the name.
  def create(feature, subject, days, tracker_id = nil)
    subject = subject.to_s.strip
    return failure(l(:text_pi_board_task_subject_missing)) if subject.empty?

    days = parse_days(days)
    return failure(l(:text_pi_board_task_days_invalid)) unless days&.positive?

    tracker = pick_tracker(feature, tracker_id)
    return failure(l(tracker_problem(feature))) unless tracker

    estimate = @context.estimate_attributes(days)
    issue = build(feature, tracker, subject, estimate)
    # Redmine silently skips attributes the user may not set: do not create a task without them.
    return failure(l(:text_pi_board_task_forbidden)) if issue.parent_issue_id != feature.id || issue.estimated_hours.nil?
    return Result.new(issue: issue, errors: [], prefill: nil) if issue.save

    prefill = { tracker_id: tracker.id, parent_issue_id: feature.id, subject: subject, **estimate.symbolize_keys }
    Result.new(issue: nil, errors: issue.errors.full_messages, prefill: prefill)
  end

  private

  # The days as a number, or nil if the text is none.
  def parse_days(text)
    text = text.to_s.strip
    text.tr(',', '.').to_f if text.match?(DAYS)
  end

  # Why no tracker can be used: none is enabled in the feature's project, or the
  # user may not create tasks there.
  def tracker_problem(feature)
    if (feature.project.trackers & @context.task_trackers).empty?
      :text_pi_board_task_no_tracker
    else
      :text_pi_board_task_forbidden
    end
  end

  def pick_tracker(feature, tracker_id)
    available = trackers(feature)
    tracker_id.present? ? available.find { |tracker| tracker.id == tracker_id.to_i } : available.first
  end

  def build(feature, tracker, subject, estimate)
    issue = Issue.new
    issue.project = feature.project
    issue.tracker = tracker
    issue.author = @user
    issue.status = tracker.default_status
    issue.priority = IssuePriority.default || IssuePriority.active.first
    issue.public_send(:safe_attributes=, { 'subject' => subject, 'parent_issue_id' => feature.id.to_s }.merge(estimate),
                      @user)
    issue
  end

  def failure(message)
    Result.new(issue: nil, errors: [message], prefill: nil)
  end
end
