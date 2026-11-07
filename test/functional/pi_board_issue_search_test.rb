require_relative '../test_helper'

class PiBoardIssueSearchTest < Redmine::ControllerTest
  tests PiBoardIssueSearchController

  def setup
    @request.session[:user_id] = 1
    @project = Project.generate!
    @project.trackers = [Tracker.find(1)]
  end

  def issue(subject = 'Billing', project: @project)
    project.trackers = [Tracker.find(1)] if project.trackers.empty?
    Issue.generate!(project: project, tracker: Tracker.find(1), subject: subject, author: User.find(1))
  end

  def search(term, extra = {})
    get :index, params: { project_id: @project.id, term: term }.merge(extra)
    assert_response :success
    JSON.parse(response.body)
  end

  def test_finds_issues_whose_number_contains_the_typed_digit
    issues = Array.new(12) { issue }
    digit = issues.first.id.to_s[-1]

    ids = search(digit).map { |r| r['id'] }

    assert_includes ids, issues.first.id
    assert(ids.all? { |id| id.to_s.include?(digit) })
  end

  def test_the_issue_with_exactly_that_number_comes_first
    issues = Array.new(12) { issue }
    target = issues.first

    assert_equal target.id, search(target.id.to_s).first['id']
  end

  def test_number_may_be_typed_with_a_hash
    target = issue

    assert_includes search("##{target.id}").map { |r| r['id'] }, target.id
  end

  def test_finds_issues_by_a_part_of_the_subject
    apple = issue('Login with Apple')
    issue('Billing')

    assert_equal [apple.id], search('apple').map { |r| r['id'] }
  end

  def test_leaves_out_the_issue_itself
    own = issue

    assert_not_includes search(own.id.to_s, issue_id: own.id).map { |r| r['id'] }, own.id
  end

  def test_answers_like_redmines_autocompletion
    target = issue('Login')

    result = search(target.id.to_s).first

    assert_equal %w[id label value], result.keys.sort
    assert_equal "Bug ##{target.id}: Login", result['label'].sub(/\A.+? #/, 'Bug #')
    assert_equal target.id, result['value']
  end

  def test_at_most_ten_results_newest_first
    Array.new(15) { issue('Billing') }

    ids = search('Billing').map { |r| r['id'] }

    assert_equal 10, ids.size
    assert_equal ids.sort.reverse, ids
  end

  def test_other_projects_only_with_scope_all
    foreign = issue('Elsewhere', project: Project.generate!)

    assert_not_includes search('Elsewhere').map { |r| r['id'] }, foreign.id
    assert_includes search('Elsewhere', scope: 'all').map { |r| r['id'] }, foreign.id
  end

  def test_issues_the_user_may_not_see_are_left_out
    secret = issue('Secret')
    Issue.where(id: secret.id).update_all(is_private: true)
    user = User.generate!
    User.add_to_project(user, @project, Role.generate!(permissions: [:view_issues]))
    @request.session[:user_id] = user.id

    assert_empty search('Secret')
  end

  def test_unknown_project_is_not_found
    get :index, params: { project_id: 0, term: '1' }

    assert_response :not_found
  end
end