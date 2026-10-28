require_relative '../test_helper'

class PiBoardPermissionsTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :issues, :issue_statuses, :trackers,
           :projects_trackers, :enumerations, :workflows, :custom_fields

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    @role = Role.find(1)                  # "Manager", jsmith's role in project 1
    @role.add_permission!(:view_program_board, :edit_program_board, :manage_capacity)
    @user = User.find(2)                  # jsmith
    @issue = Issue.find(1)                # in project 1
  end

  # Fresh records each time: User caches its roles and Project its modules, and
  # the tests change both.
  def permissions
    PiBoardPermissions.new(Project.find(@project.id), User.find(@user.id))
  end

  def test_board_permissions_follow_the_role
    assert permissions.view?
    assert permissions.edit?
    assert permissions.manage_capacity?

    @role.remove_permission!(:edit_program_board)
    @role.remove_permission!(:manage_capacity)
    assert permissions.view?
    assert_not permissions.edit?
    assert_not permissions.manage_capacity?
  end

  def test_nothing_allowed_when_module_disabled
    @project.disable_module!(:program_board)
    assert_not permissions.view?
    assert_not permissions.edit?
    assert_not permissions.edit_issue?(@issue)
  end

  def test_editing_an_issue_needs_board_and_redmine_permission
    assert permissions.edit_issue?(@issue)

    @role.remove_permission!(:edit_issues)
    @role.remove_permission!(:edit_own_issues)
    assert_not permissions.edit_issue?(@issue), 'Redmine edit permission is required'

    @role.add_permission!(:edit_issues)
    @role.remove_permission!(:edit_program_board)
    assert_not permissions.edit_issue?(@issue), 'board edit permission is required'
  end

  def test_adding_an_issue_needs_redmine_permission_for_the_tracker
    tracker = @project.trackers.first
    assert permissions.add_issue?(@project, tracker)

    @role.set_permission_trackers(:add_issues, [@project.trackers.last.id])
    @role.save!
    assert_not permissions.add_issue?(@project, tracker), 'tracker not allowed by the role'

    @role.remove_permission!(:add_issues)
    assert_not permissions.add_issue?(@project, @project.trackers.last)
  end

  def test_workflow_read_only_fields_cannot_be_edited
    assert permissions.edit_attribute?(@issue, 'fixed_version_id')

    WorkflowPermission.create!(role_id: @role.id, tracker_id: @issue.tracker_id, old_status_id: @issue.status_id,
                               field_name: 'fixed_version_id', rule: 'readonly')
    issue = Issue.find(@issue.id)
    assert permissions.edit_issue?(issue), 'other fields stay editable'
    assert_not permissions.edit_attribute?(issue, 'fixed_version_id')
    assert permissions.edit_attribute?(issue, 'subject')
  end

  def test_read_only_custom_fields_cannot_be_edited
    field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     is_for_all: true, trackers: Tracker.all)
    assert permissions.edit_attribute?(Issue.find(@issue.id), field)

    WorkflowPermission.create!(role_id: @role.id, tracker_id: @issue.tracker_id, old_status_id: @issue.status_id,
                               field_name: field.id.to_s, rule: 'readonly')
    assert_not permissions.edit_attribute?(Issue.find(@issue.id), field)
  end

  def test_no_attribute_editable_without_board_permission
    @role.remove_permission!(:edit_program_board)
    assert_not permissions.edit_attribute?(@issue, 'subject')
  end

  def test_managing_relations_needs_redmine_permission
    assert permissions.manage_relations?(@issue)

    @role.remove_permission!(:manage_issue_relations)
    assert_not permissions.manage_relations?(@issue)
  end

  def test_issues_the_user_cannot_see_are_never_editable
    issue = Issue.find(12)                # in project 1, neither by nor for jsmith
    @role.update!(issues_visibility: 'own')
    assert_not issue.visible?(User.find(@user.id))
    assert_not permissions.edit_issue?(issue)
    assert_not permissions.manage_relations?(issue)
  end

  def test_write_permissions_cannot_be_given_to_anonymous_or_non_members
    [Role.anonymous, Role.non_member].each do |role|
      names = role.setable_permissions.map(&:name)
      assert_includes names, :view_program_board
      assert_not_includes names, :edit_program_board
      assert_not_includes names, :manage_capacity
    end
  end
end
