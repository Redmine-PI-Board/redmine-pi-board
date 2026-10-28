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
end
