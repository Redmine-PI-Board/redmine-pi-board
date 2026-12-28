# frozen_string_literal: true

require_relative '../test_helper'

class PiBoardScopeTest < ActiveSupport::TestCase
  # eCookbook (1) has the subprojects 3, 4 and the private 5; 6 sits below 5.
  SUBTREE = [1, 3, 4, 5, 6]

  def test_issues_include_project_and_all_subprojects
    issues = PiBoardScope.new(Project.find(1), User.find(1)).issues  # admin

    assert_equal Issue.where(project_id: SUBTREE).ids.sort, issues.ids.sort
    assert issues.map(&:project_id).uniq.size > 1, 'fixtures should cover subprojects'
  end

  def test_issues_respect_visibility
    issues = PiBoardScope.new(Project.find(1), User.anonymous).issues

    assert_not_empty issues
    assert_empty issues.where(project_id: 5), 'private subproject must stay hidden'
    assert_empty issues.where(is_private: true)
  end

  def test_tasks_and_features_follow_the_tracker_settings
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature' })
    scope = PiBoardScope.new(Project.find(1), User.find(1), settings: settings)

    assert_not_empty scope.tasks
    assert_not_empty scope.features
    assert_equal [1], scope.tasks.distinct.pluck(:tracker_id)
    assert_equal [2], scope.features.distinct.pluck(:tracker_id)
    assert_equal scope.issues.where(tracker_id: [1, 2]).ids.sort, (scope.tasks.ids + scope.features.ids).sort
  end

  def test_no_tasks_or_features_without_tracker_settings
    scope = PiBoardScope.new(Project.find(1), User.find(1), settings: PiBoardSettings.new(nil))

    assert_empty scope.tasks
    assert_empty scope.features
  end

  def test_closed_and_archived_subprojects_are_left_out
    Project.find(3).update_column(:status, Project::STATUS_CLOSED)
    Project.find(4).update_column(:status, Project::STATUS_ARCHIVED)
    scope = PiBoardScope.new(Project.find(1), User.find(1))

    assert_equal [1, 5, 6], scope.projects.ids.sort
    assert_empty scope.issues.where(project_id: [3, 4])
  end

  def test_a_closed_board_project_still_shows_its_issues
    Project.find(1).update_column(:status, Project::STATUS_CLOSED)
    scope = PiBoardScope.new(Project.find(1), User.find(1))

    assert_includes scope.projects.ids, 1
    assert_not_empty scope.issues.where(project_id: 1)
  end

  # A single issue is looked up without the condition for many: whoever asks, and whatever the issue, it is found
  # exactly when it is among the tasks or the features.
  def test_a_single_issue_is_found_exactly_when_it_is_among_all_of_them
    settings = PiBoardSettings.new('tracker_roles' => { '1' => 'task', '2' => 'feature' })
    Project.find(3).update_column(:status, Project::STATUS_CLOSED)
    Issue.where(project_id: 1, tracker_id: 1).limit(2).update_all(is_private: true)
    own = Role.generate!(permissions: [:view_issues], issues_visibility: 'own')
    features_only = Role.generate!(permissions: [:view_issues]).tap { |role| role.set_permission_trackers(:view_issues, [2]) }.tap(&:save!)
    users = [own, features_only].map { |role| User.generate!.tap { |user| User.add_to_project(user, Project.find(1), role) } }
    Issue.where(project_id: 1, tracker_id: 1).last.update_column(:assigned_to_id, users.first.id)

    [*users, User.find(1), User.find(2), User.find(9), User.anonymous].each do |user|
      scope = PiBoardScope.new(Project.find(1), user, settings: settings)
      assert_equal scope.tasks.ids.sort, Issue.ids.select { |id| scope.task(id) }.sort, user.login
      assert_equal scope.features.ids.sort, Issue.ids.select { |id| scope.feature(id) }.sort, user.login
    end
  end

  # A parent with the module shows the change, one without it does not, nor does a project beside or below.
  def test_the_boards_of_a_project_are_its_own_and_those_of_its_parents
    [1, 2, 5, 6].each { |id| Project.find(id).enable_module!(:program_board) }

    assert_equal [1, 5], PiBoardScope.boards_for([5]).map(&:id).sort
    assert_equal [1], PiBoardScope.boards_for([3, 4]).map(&:id)
    assert_equal [1, 2, 5, 6], PiBoardScope.boards_for([6, 2, nil]).map(&:id).sort
    assert_empty PiBoardScope.boards_for([nil])
  end
end
