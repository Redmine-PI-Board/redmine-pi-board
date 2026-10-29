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
      on_board?(target_project) &&
      user.allowed_to?(:add_issues, target_project) &&
      Issue.allowed_target_trackers(target_project, user).include?(tracker)
  end

  def edit_issue?(issue)
    edit? && on_board?(issue.project) && issue.visible?(user) && issue.attributes_editable?(user)
  end

  # Whether the user may change one attribute of the issue: a core attribute
  # name such as "fixed_version_id", or a CustomField. On top of #edit_issue?
  # this applies the workflow's read-only fields and the tracker's disabled
  # fields, which Redmine would otherwise silently skip on save.
  def edit_attribute?(issue, attribute)
    return false unless edit_issue?(issue)

    if attribute.is_a?(CustomField)
      issue.editable_custom_fields(user).include?(attribute)
    else
      issue.safe_attribute?(attribute.to_s, user)
    end
  end

  # Creating a relation (e.g. a dependency) from one issue to another: as in
  # Redmine, both issues must be visible and the relation is managed in the
  # project of the issue it starts from.
  def manage_relation?(issue_from, issue_to)
    edit? &&
      on_board?(issue_from.project) &&
      issue_from.visible?(user) && issue_to.visible?(user) &&
      user.allowed_to?(:manage_issue_relations, issue_from.project)
  end

  private

  # The board changes only issues of its project and the subprojects below it.
  def on_board?(target_project)
    target_project.present? && project.is_or_is_ancestor_of?(target_project)
  end
end
