# The board's write path for tasks created in the breakdown (PB-306): creates a
# Redmine issue as the acting user, so Redmine's permissions, validations and
# workflow rules apply as in its own issue form.
class PiBoardTaskCreator
  include Redmine::I18n

  # issue: the created issue, nil on failure. errors: messages. prefill: attributes
  # for Redmine's full "New issue" form when Redmine's validation refused the task.
  Result = Data.define(:issue, :errors, :prefill)

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user)
  end

  # The task trackers that can be used below the feature: the configured ones that
  # are enabled in the feature's project and that the user may create issues of.
  def trackers(feature)
    allowed = Issue.allowed_target_trackers(feature.project, @user).to_a
    Tracker.where(id: task_tracker_ids).sorted.to_a & allowed
  end

  # Creates a task under the feature from a typed line (see PiBoardTaskLine).
  def create(feature, line, tracker_id = nil)
    parsed = PiBoardTaskLine.parse(line)
    return failure(l(:text_pi_board_task_line_invalid)) unless parsed&.days&.positive?
    return failure(l(:text_pi_board_task_forbidden)) unless permitted?(feature)

    tracker = pick_tracker(feature, tracker_id)
    return failure(l(:text_pi_board_task_no_tracker)) unless tracker

    hours = parsed.days * @context.settings.hours_per_day
    issue = build(feature, tracker, parsed.subject, hours)
    # Redmine silently skips attributes the user may not set: do not create a task without them.
    return failure(l(:text_pi_board_task_forbidden)) if issue.parent_issue_id != feature.id || issue.estimated_hours.nil?
    return Result.new(issue: issue, errors: [], prefill: nil) if issue.save

    prefill = { tracker_id: tracker.id, parent_issue_id: feature.id, subject: parsed.subject, estimated_hours: hours }
    Result.new(issue: nil, errors: issue.errors.full_messages, prefill: prefill)
  end

  private

  def permitted?(feature)
    @permissions.edit? && @user.allowed_to?(:add_issues, feature.project)
  end

  def pick_tracker(feature, tracker_id)
    available = trackers(feature)
    tracker_id.present? ? available.find { |tracker| tracker.id == tracker_id.to_i } : available.first
  end

  # The ids of the configured task trackers, whichever way the settings name them.
  def task_tracker_ids
    [@context.settings, @context].each do |source|
      %i[task_tracker_ids task_trackers].each do |name|
        next unless source.respond_to?(name, true)

        return Array(source.send(name)).map { |item| item.respond_to?(:id) ? item.id : item.to_i }
      end
    end
    []
  end

  def build(feature, tracker, subject, hours)
    issue = Issue.new
    issue.project = feature.project
    issue.tracker = tracker
    issue.author = @user
    issue.status = tracker.default_status
    issue.priority = IssuePriority.default || IssuePriority.active.first
    issue.public_send(:safe_attributes=, { 'subject' => subject, 'estimated_hours' => hours.to_s,
                                           'parent_issue_id' => feature.id.to_s }, @user)
    issue
  end

  def failure(message)
    Result.new(issue: nil, errors: [message], prefill: nil)
  end
end
