require_relative '../test_helper'

class PiBoardIssueSearchHookTest < Redmine::ControllerTest
  tests IssuesController

  def setup
    @request.session[:user_id] = 1
    project = Project.generate!
    project.trackers = [Tracker.find(1)]
    @issue = Issue.generate!(project: project, tracker: Tracker.find(1), author: User.find(1))
  end

  def test_issue_page_offers_the_number_search_for_its_relation_form
    get :show, params: { id: @issue.id }

    assert_response :success
    assert_select '#pi-board-issue-search[data-url]', 1
    assert_select "#pi-board-issue-search[data-url*='issue_id=#{@issue.id}']", 1
    assert_select "#pi-board-issue-search[data-url*='project_id=']", 1
  end

  def test_the_search_covers_all_projects_only_if_cross_project_relations_are_allowed
    with_settings cross_project_issue_relations: '1' do
      get :show, params: { id: @issue.id }
      assert_select "#pi-board-issue-search[data-url*='scope=all']", 1
    end
    with_settings cross_project_issue_relations: '0' do
      get :show, params: { id: @issue.id }
      assert_select "#pi-board-issue-search[data-url*='scope=']", 0
    end
  end

  def test_issue_page_loads_the_script
    get :show, params: { id: @issue.id }

    assert_select "script[src*='pi_board_issue_search']", 1
  end
end