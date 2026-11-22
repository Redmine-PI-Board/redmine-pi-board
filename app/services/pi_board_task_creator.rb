# frozen_string_literal: true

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
  # The result of a task created in a cell (PB-301); fields names what is missing or wrong by form field.
  CellResult = Data.define(:issue, :errors, :fields, :prefill)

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

  # Creates a task in a cell of the board (PB-301): under the feature, in the project of the team, with the
  # team and the iteration of the cell, its assignee and, optionally, predecessors. Everything or nothing
  # is saved.
  def create_in_cell(feature, subject:, days:, assignee:, team: nil, iteration: nil, tracker_id: nil,
                     description: nil, predecessors: [])
    fields = missing_fields(feature, subject, days, assignee)
    return cell_failure(fields.values, fields) if fields.any?
    return cell_failure([l(:text_pi_board_iteration_locked)]) if iteration&.locked?

    project = cell_project(feature, team)
    tracker = pick_tracker_in(project, tracker_id)
    return cell_failure([l(project_tracker_problem(project))]) unless tracker

    attributes = cell_attributes(feature, subject.to_s.strip, parse_days(days), assignee, team, iteration, description)
    issue = build_in(project, tracker, attributes)
    # Redmine silently skips attributes the user may not set: do not create a task without them.
    return cell_failure([l(:text_pi_board_task_forbidden)]) unless cell_task_complete?(issue, feature, assignee, iteration)

    save_with_predecessors(issue, predecessors, project, tracker)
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
    if !feature.project.trackers.intersect?(@context.task_trackers)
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

  def missing_fields(feature, subject, days, assignee)
    fields = {}
    fields[:subject] = l(:text_pi_board_task_subject_missing) if subject.to_s.strip.empty?
    fields[:feature] = l(:text_pi_board_task_feature_missing) unless feature
    fields[:days] = l(:text_pi_board_task_days_invalid) unless parse_days(days)&.positive?
    fields[:assignee] = l(:text_pi_board_task_assignee_missing) unless assignee
    fields
  end

  def cell_failure(errors, fields = {})
    CellResult.new(issue: nil, errors: errors, fields: fields, prefill: nil)
  end

  # The project of the new task: the team's subproject, or with teams in a custom field the feature's.
  def cell_project(feature, team)
    return feature.project unless @context.settings.team_source == 'subprojects'

    team ? team.project : @context.project
  end

  def pick_tracker_in(project, tracker_id)
    available = @context.task_trackers.select { |tracker| @permissions.add_issue?(project, tracker) }
    tracker_id.present? ? available.find { |tracker| tracker.id == tracker_id.to_i } : available.first
  end

  def project_tracker_problem(project)
    !project.trackers.intersect?(@context.task_trackers) ? :text_pi_board_task_no_tracker : :text_pi_board_task_forbidden
  end

  def cell_attributes(feature, subject, days, assignee, team, iteration, description)
    attributes = { 'subject' => subject, 'description' => description.to_s, 'parent_issue_id' => feature.id.to_s,
                   'assigned_to_id' => assignee.id.to_s }.merge(@context.estimate_attributes(days))
    attributes = attributes.deep_merge(@context.iteration_attributes(iteration)) if iteration
    attributes.deep_merge(team_field_attributes(team))
  end

  # With teams in a custom field the team of the task is that field's value; with subprojects it is the project.
  def team_field_attributes(team)
    field = @context.settings.team_field
    return {} unless team && @context.settings.team_source == 'custom_field' && field

    { 'custom_field_values' => { field.id.to_s => team.field_value.to_s } }
  end

  def build_in(project, tracker, attributes)
    issue = Issue.new
    issue.project = project
    issue.tracker = tracker
    issue.author = @user
    issue.status = tracker.default_status
    issue.priority = IssuePriority.default || IssuePriority.active.first
    issue.public_send(:safe_attributes=, attributes, @user)
    issue
  end

  def cell_task_complete?(issue, feature, assignee, iteration)
    issue.parent_issue_id == feature.id && issue.estimated_hours && issue.assigned_to_id == assignee.id &&
      (iteration.nil? || @context.iteration_of(issue)&.id == iteration.id)
  end

  # Saves the task and its predecessors as relations in one transaction, so a refused relation leaves no task.
  def save_with_predecessors(issue, predecessors, project, tracker)
    errors = []
    saved = false
    Issue.transaction do
      unless issue.save
        errors = issue.errors.full_messages
        raise ActiveRecord::Rollback
      end
      errors = link_predecessors(issue, predecessors)
      raise ActiveRecord::Rollback if errors.any?

      saved = true
    end
    return CellResult.new(issue: issue, errors: [], fields: {}, prefill: nil) if saved

    CellResult.new(issue: nil, errors: errors, fields: {}, prefill: prefill_for(issue, project, tracker))
  end

  def link_predecessors(issue, ids)
    scope = PiBoardScope.new(@context.project, @user)
    updater = PiBoardDependencyUpdater.new(@context, @user)
    Array(ids).map(&:to_s).reject(&:blank?).uniq.each do |id|
      other = scope.tasks.find_by(id: id)
      return [l(:text_pi_board_dependency_failed)] unless other

      errors = updater.add(issue, other, 'predecessor')
      return errors if errors.any?
    end
    []
  end

  # The attributes for Redmine's full "New issue" form when Redmine's validation refused the task.
  def prefill_for(issue, project, tracker)
    { project_id: project.id, tracker_id: tracker.id, parent_issue_id: issue.parent_issue_id, subject: issue.subject,
      assigned_to_id: issue.assigned_to_id, estimated_hours: issue.estimated_hours }.compact
  end

  def failure(message)
    Result.new(issue: nil, errors: [message], prefill: nil)
  end
end
