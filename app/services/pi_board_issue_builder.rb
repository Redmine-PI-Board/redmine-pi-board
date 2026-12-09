# frozen_string_literal: true

# A new issue of the board's write path, set up as Redmine's own
# "New issue" form does: project, tracker, author, the tracker's default status
# and the default priority first, then the given attributes as the acting user,
# so Redmine's permissions, workflow and validations apply. Redmine silently
# skips attributes the user may not set: callers check that what they need is
# there before they save.
module PiBoardIssueBuilder
  # What creating an issue gave. issue: the created issue, nil if refused. errors: messages.
  # fields: what is missing or wrong by form field (a task in a cell). prefill: when Redmine's
  # validation refused a task, its attributes with project_id for Redmine's full "New issue" form.
  Result = Data.define(:issue, :errors, :fields, :prefill) do
    def self.created(issue) = new(issue: issue, errors: [], fields: {}, prefill: nil)
    def self.refused(errors, fields: {}, prefill: nil) = new(issue: nil, errors: Array(errors), fields: fields, prefill: prefill)
  end

  def self.build(project:, tracker:, user:, attributes:, priority: nil)
    issue = Issue.new
    issue.project = project
    issue.tracker = tracker
    issue.author = user
    issue.status = tracker.default_status
    issue.priority = priority || IssuePriority.default || IssuePriority.active.first
    issue.public_send(:safe_attributes=, attributes, user)
    issue
  end
end
