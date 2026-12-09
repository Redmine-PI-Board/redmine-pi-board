# frozen_string_literal: true

require_relative '../test_helper'

class PiBoardPermissionsTest < ActiveSupport::TestCase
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

  def test_the_board_module_brings_three_permissions_for_the_roles
    permissions = Redmine::AccessControl.permissions.select { |permission| permission.project_module == :program_board }

    assert_equal [:view_program_board, :edit_program_board, :manage_capacity], permissions.map(&:name)
    assert_equal ['View program board', 'Edit program board', 'Manage capacity'],
                 permissions.map { |permission| I18n.t(:"permission_#{permission.name}", locale: :en) }
    assert permissions.none?(&:public?), 'each one is granted by a role'
  end

  def test_board_permissions_follow_the_role
    assert permissions.edit?
    assert permissions.manage_capacity?

    @role.remove_permission!(:edit_program_board)
    @role.remove_permission!(:manage_capacity)
    assert_not permissions.edit?
    assert_not permissions.manage_capacity?
  end

  def test_nothing_allowed_when_module_disabled
    @project.disable_module!(:program_board)
    assert_not permissions.edit?
    assert_not permissions.edit_attribute?(@issue, 'subject')
  end

  def test_editing_an_issue_needs_board_and_redmine_permission
    assert permissions.edit_attribute?(@issue, 'subject')

    @role.remove_permission!(:edit_issues)
    @role.remove_permission!(:edit_own_issues)
    assert_not permissions.edit_attribute?(@issue, 'subject'), 'Redmine edit permission is required'

    @role.add_permission!(:edit_issues)
    @role.remove_permission!(:edit_program_board)
    assert_not permissions.edit_attribute?(@issue, 'subject'), 'board edit permission is required'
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
    assert permissions.edit_attribute?(issue, 'subject'), 'other fields stay editable'
    assert_not permissions.edit_attribute?(issue, 'fixed_version_id')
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
    other = Issue.find(2)
    assert permissions.manage_relation?(@issue, other)

    @role.remove_permission!(:manage_issue_relations)
    assert_not permissions.manage_relation?(@issue, other)
  end

  # A relation made in Redmine can start from an issue outside the board: the
  # removal is checked from the card's side, with Redmine's own rule for it.
  def test_a_dependency_to_an_issue_outside_the_board_can_be_removed_from_the_card
    outside = Issue.find(4)               # in project 2, outside the board's tree; jsmith is a developer there
    relation = with_settings(cross_project_issue_relations: '1') do
      IssueRelation.create!(issue_from: outside, issue_to: @issue, relation_type: 'precedes')
    end

    assert permissions.remove_relation?(@issue, relation)
    assert_not permissions.remove_relation?(outside, relation), 'the card must be on the board'
  end

  def test_removing_a_dependency_needs_the_board_and_redmine_permission
    relation = IssueRelation.create!(issue_from: @issue, issue_to: Issue.find(2), relation_type: 'precedes')
    assert permissions.remove_relation?(@issue, relation)

    @role.remove_permission!(:manage_issue_relations)
    assert_not permissions.remove_relation?(@issue, relation), 'Redmine relation permission is required'

    @role.add_permission!(:manage_issue_relations)
    @role.remove_permission!(:edit_program_board)
    assert_not permissions.remove_relation?(@issue, relation), 'board edit permission is required'
  end

  def test_relations_need_both_issues_visible
    hidden = Issue.find(12)               # in project 1, neither by nor for jsmith
    @role.update!(issues_visibility: 'own')
    assert_not permissions.manage_relation?(Issue.find(1), hidden)
    assert_not permissions.manage_relation?(hidden, Issue.find(1))
  end

  def test_only_issues_and_projects_of_the_board
    outside = Issue.find(4)               # in project 2, outside the board's tree

    assert_not permissions.edit_attribute?(outside, 'subject')
    assert_not permissions.manage_relation?(outside, @issue)
    assert_not permissions.add_issue?(Project.find(2), Project.find(2).trackers.first)
    assert permissions.add_issue?(Project.find(3), Project.find(3).trackers.first), 'subprojects belong to the board'
  end

  def test_issues_the_user_cannot_see_are_never_editable
    issue = Issue.find(12)                # in project 1, neither by nor for jsmith
    @role.update!(issues_visibility: 'own')
    assert_not issue.visible?(User.find(@user.id))
    assert_not permissions.edit_attribute?(issue, 'subject')
  end

  def test_write_permissions_cannot_be_given_to_anonymous_or_non_members
    [Role.anonymous, Role.non_member].each do |role|
      names = role.setable_permissions.map(&:name)
      assert_includes names, :view_program_board
      assert_not_includes names, :edit_program_board
      assert_not_includes names, :manage_capacity
    end
  end

  def absence_permissions(values = { 'tracker_roles' => { '3' => 'absence' }, 'absence_project_id' => '2' })
    PiBoardPermissions.new(Project.find(@project.id), User.find(@user.id), settings: PiBoardSettings.new(values))
  end

  def test_adding_an_absence_needs_the_board_and_add_issues_in_the_absence_project
    assert absence_permissions.add_absence?, 'the absence project need not be on the board'

    assert_not absence_permissions('tracker_roles' => { '3' => 'absence' }).add_absence?, 'no absence project'
    assert_not absence_permissions('absence_project_id' => '2').add_absence?, 'no absence tracker'
    Role.find(2).remove_permission!(:add_issues)      # jsmith is a developer in project 2
    assert_not absence_permissions.add_absence?
  end

  def test_adding_an_absence_needs_edit_program_board
    @role.remove_permission!(:edit_program_board)
    assert_not absence_permissions.add_absence?
  end

  def test_editing_an_absence_follows_redmine_in_any_project
    absence = Issue.generate!(project: Project.find(2), tracker_id: 3)

    assert absence_permissions.edit_absence?(absence)
    assert_not absence_permissions.edit_absence?(Issue.generate!(project: Project.find(2), tracker_id: 1)), 'no absence'

    Role.find(2).remove_permission!(:edit_issues)     # jsmith is a developer in project 2
    assert_not absence_permissions.edit_absence?(absence)
  end
end
