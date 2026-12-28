# frozen_string_literal: true

# Who may do what on a program board. The board's own permissions are checked in
# the board's project. Every change to an issue also needs Redmine's permission in
# the issue's project, so the board never allows more than Redmine itself does.
class PiBoardPermissions
  def initialize(project, user = User.current, settings: PiBoardSettings.for(project))
    @project = project
    @user = user
    @settings = settings
  end

  # Create, move and edit tasks, manage dependencies, add features. Without it
  # the board is read-only. Kept, as the board asks for each of its cells.
  def edit?
    return @edit if defined?(@edit)

    @edit = user.allowed_to?(:edit_program_board, project)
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

  # Creating an absence: the board can create absences (see
  # PiBoardSettings#absence_tracker) and the user may add such an issue in the
  # absence project, which need not be a project of the board.
  def add_absence?
    tracker = settings.absence_tracker
    edit? && tracker.present? &&
      user.allowed_to?(:add_issues, settings.absence_project) &&
      Issue.allowed_target_trackers(settings.absence_project, user).include?(tracker)
  end

  # Changing the dates of an absence, in whatever project it is.
  def edit_absence?(issue)
    edit? && settings.absence_tracker_ids.include?(issue.tracker_id) &&
      issue.visible?(user) && issue.attributes_editable?(user) &&
      %w[start_date due_date].all? { |attribute| issue.safe_attribute?(attribute, user) }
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

  # Removing a dependency of a card: checked from the card's side, as creating
  # it is, since Redmine may store the relation the other way round. Redmine's own
  # check allows it with the relation permission in either issue's project.
  def remove_relation?(card, relation)
    edit? && on_board?(card.project) && relation.deletable?(user)
  end

  private

  attr_reader :project, :user, :settings

  def edit_issue?(issue)
    edit? && on_board?(issue.project) && issue.visible?(user) && issue.attributes_editable?(user)
  end

  # The board changes only issues of its project and the subprojects below it.
  def on_board?(target_project)
    target_project.present? && project.is_or_is_ancestor_of?(target_project)
  end
end
