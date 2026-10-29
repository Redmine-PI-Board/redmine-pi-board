require_relative '../test_helper'

class PiBoardScopeTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules, :issues, :issue_statuses, :trackers,
           :projects_trackers, :enumerations

  # eCookbook (1) has the subprojects 3, 4 and the private 5; 6 sits below 5.
  SUBTREE = [1, 3, 4, 5, 6]

  def test_issues_include_project_and_all_subprojects
    issues = PiBoardScope.new(Project.find(1), User.find(1)).issues  # admin

    assert_equal Issue.where(project_id: SUBTREE).ids.sort, issues.ids.sort
    assert issues.map(&:project_id).uniq.size > 1, 'fixtures should cover subprojects'
  end

  def test_issues_exclude_projects_outside_the_tree
    issues = PiBoardScope.new(Project.find(1), User.find(1)).issues

    assert_empty issues.where.not(project_id: SUBTREE)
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
end
