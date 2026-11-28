# frozen_string_literal: true

# The board's write path for new tasks, from the breakdown and in a
# cell: creates a Redmine issue as the acting user (PiBoardIssueBuilder),
# so Redmine's permissions, validations and workflow rules apply as in its own
# issue form.
class PiBoardTaskCreator
  include Redmine::I18n

  # issue: the created issue, nil on failure. errors: messages. fields: what is
  # missing or wrong by form field (a task in a cell). prefill: attributes
  # for Redmine's full "New issue" form when Redmine's validation refused the task.
  Result = Data.define(:issue, :errors, :fields, :prefill) do
    def self.created(issue) = new(issue: issue, errors: [], fields: {}, prefill: nil)
    def self.refused(errors, fields: {}, prefill: nil) = new(issue: nil, errors: errors, fields: fields, prefill: prefill)
  end

  def initialize(context, user = User.current)
    @context = context
    @user = user
    @permissions = PiBoardPermissions.new(context.project, user)
  end

  # The task trackers that can be used in a project: the configured ones the user
  # may create issues of there (PiBoardPermissions#add_issue?).
  def trackers(project)
    @context.task_trackers.select { |tracker| @permissions.add_issue?(project, tracker) }
  end

  # Creates a task under the feature from its name and its estimate in days, typed in
  # separate fields: the estimate is not read from the name.
  def create(feature, subject, days, tracker_id = nil)
    subject = subject.to_s.strip
    return failure(l(:text_pi_board_task_subject_missing)) if subject.empty?

    days = PiBoardDays.parse(days)
    return failure(l(:text_pi_board_task_days_invalid)) unless days&.positive?

    tracker = pick_tracker(feature.project, tracker_id)
    return failure(l(tracker_problem(feature.project))) unless tracker

    estimate = @context.estimate_attributes(days)
    issue = PiBoardIssueBuilder.build(project: feature.project, tracker: tracker, user: @user,
                                      attributes: { 'subject' => subject, 'parent_issue_id' => feature.id.to_s }.merge(estimate))
    # Redmine silently skips attributes the user may not set: do not create a task without them.
    return failure(l(:text_pi_board_task_forbidden)) unless task_complete?(issue, feature)
    return Result.created(issue) if issue.save

    prefill = { tracker_id: tracker.id, parent_issue_id: feature.id, subject: subject, **estimate.symbolize_keys }
    Result.refused(issue.errors.full_messages, prefill: prefill)
  end

  # Creates a task in a cell of the board: under the feature, in the project of the team, with the
  # team and the iteration of the cell, its assignee and, optionally, predecessors. Everything or nothing
  # is saved.
  def create_in_cell(feature, subject:, days:, assignee:, team: nil, iteration: nil, tracker_id: nil,
                     description: nil, predecessors: [])
    fields = missing_fields(feature, subject, days, assignee)
    return Result.refused(fields.values, fields: fields) if fields.any?
    return failure(l(:text_pi_board_iteration_locked)) if iteration&.locked?

    project = cell_project(feature, team)
    tracker = pick_tracker(project, tracker_id)
    return failure(l(tracker_problem(project))) unless tracker

    attributes = cell_attributes(feature, subject: subject.to_s.strip, days: PiBoardDays.parse(days), assignee: assignee,
                                 team: team, iteration: iteration, description: description)
    issue = PiBoardIssueBuilder.build(project: project, tracker: tracker, user: @user, attributes: attributes)
    # Redmine silently skips attributes the user may not set: do not create a task without them.
    return failure(l(:text_pi_board_task_forbidden)) unless cell_task_complete?(issue, feature, assignee, iteration)

    save_with_predecessors(issue, predecessors, project, tracker)
  end

  private

  # Why no task tracker can be used in a project: none is enabled there, or the
  # user may not create tasks there.
  def tracker_problem(project)
    project.trackers.intersect?(@context.task_trackers) ? :text_pi_board_task_forbidden : :text_pi_board_task_no_tracker
  end

  def pick_tracker(project, tracker_id)
    available = trackers(project)
    tracker_id.present? ? available.find { |tracker| tracker.id == tracker_id.to_i } : available.first
  end

  def missing_fields(feature, subject, days, assignee)
    fields = {}
    fields[:subject] = l(:text_pi_board_task_subject_missing) if subject.to_s.strip.empty?
    fields[:feature] = l(:text_pi_board_task_feature_missing) unless feature
    fields[:days] = l(:text_pi_board_task_days_invalid) unless PiBoardDays.parse(days)&.positive?
    fields[:assignee] = l(:text_pi_board_task_assignee_missing) unless assignee
    fields
  end

  # The project of the new task: the team's subproject, or with teams in a custom field the feature's.
  def cell_project(feature, team)
    return feature.project unless @context.settings.team_source == 'subprojects'

    team ? team.project : @context.project
  end

  def cell_attributes(feature, subject:, days:, assignee:, team:, iteration:, description:)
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

  def task_complete?(issue, feature)
    issue.parent_issue_id == feature.id && !issue.estimated_hours.nil?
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
    return Result.created(issue) if saved

    Result.refused(errors, prefill: prefill_for(issue, project, tracker))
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
    Result.refused([message])
  end
end
