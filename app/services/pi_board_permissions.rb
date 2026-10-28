# Who may do what on a program board. The board's own permissions are checked in
# the board's project. Every change to an issue also needs Redmine's permission in
# the issue's project, so the board never allows more than Redmine itself does.
class PiBoardPermissions
  attr_reader :project, :user

  def initialize(project, user = User.current)
    @project = project
    @user = user
  end

  def view?
    user.allowed_to?(:view_program_board, project)
  end

  # Create, move and edit tasks, manage dependencies, add features. Without it
  # the board is read-only.
  def edit?
    user.allowed_to?(:edit_program_board, project)
  end

  def manage_capacity?
    user.allowed_to?(:manage_capacity, project)
  end

  def add_issue?(target_project, tracker)
    edit? &&
      user.allowed_to?(:add_issues, target_project) &&
      Issue.allowed_target_trackers(target_project, user).include?(tracker)
  end

  def edit_issue?(issue)
    edit? && issue.visible?(user) && issue.attributes_editable?(user)
  end

  def manage_relations?(issue)
    edit? && issue.visible?(user) && user.allowed_to?(:manage_issue_relations, issue.project)
  end
end
