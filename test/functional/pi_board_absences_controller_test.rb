# frozen_string_literal: true

require_relative '../test_helper'

# Creating absences and changing their dates through the write path.
class PiBoardAbsencesControllerTest < Redmine::ControllerTest
  def setup
    @project = Project.find(1)            # members: jsmith (2, Manager), dlopper (3, Developer)
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board)
    Role.find(2).add_permission!(:view_program_board)
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature', '3' => 'absence' },
                  'absence_project_id' => '1' }
    @request.session[:user_id] = 2
  end

  def create(params = {})
    with_settings(plugin_redmine_pi_board: @settings) do
      post :create, params: { project_id: @project.identifier, user_id: '3',
                              start_date: '2026-10-08', due_date: '2026-10-12' }.merge(params)
    end
  end

  def update(issue, params = {})
    with_settings(plugin_redmine_pi_board: @settings) do
      patch :update, params: { project_id: @project.identifier, id: issue.id,
                               start_date: '2026-10-09', due_date: '2026-10-13' }.merge(params)
    end
  end

  def absence(**attrs)
    Issue.generate!(project: @project, tracker_id: 3, assigned_to_id: 3, start_date: '2026-10-08',
                    due_date: '2026-10-12', **attrs)
  end

  def errors
    response.parsed_body['errors']
  end

  def test_create_adds_an_absence_issue_for_the_person_as_the_acting_user
    assert_difference 'Issue.count' do
      create
    end

    assert_response :success
    issue = Issue.order(:id).last
    assert_equal [1, 3, 3, 2], [issue.project_id, issue.tracker_id, issue.assigned_to_id, issue.author_id]
    assert_equal [Date.new(2026, 10, 8), Date.new(2026, 10, 12)], [issue.start_date, issue.due_date]
    assert_equal 'Absence: Dave Lopper', issue.subject
  end

  # As a new task does, the absence takes the first active priority when none is the default.
  def test_create_works_without_a_default_priority
    IssuePriority.where(is_default: true).find_each { |priority| priority.update!(is_default: false) }

    assert_difference 'Issue.count' do
      create
    end

    assert_response :success
    assert_equal IssuePriority.active.first, Issue.order(:id).last.priority
  end

  def test_create_needs_both_dates
    assert_no_difference 'Issue.count' do
      create(due_date: '')
    end
    assert_response :unprocessable_content
    assert_equal ['An absence needs a start date and a due date.'], errors
  end

  def test_create_returns_redmines_validation_errors
    assert_no_difference 'Issue.count' do
      create(start_date: '2026-10-12', due_date: '2026-10-08')
    end
    assert_response :unprocessable_content
    assert_match(/Due date must be greater than start date/, errors.join)
  end

  def test_create_for_someone_who_cannot_be_assigned_in_the_absence_project
    @settings['absence_project_id'] = '2'           # jsmith may add issues there, dlopper is no member
    assert_no_difference 'Issue.count' do
      create
    end
    assert_response :unprocessable_content
    assert_match(/Assignee is invalid/, errors.join)
  end

  def test_create_for_someone_who_is_not_on_the_board
    assert_no_difference 'Issue.count' do
      create(user_id: '4')
    end
    assert_response :not_found
  end

  def test_create_needs_add_issues_in_the_absence_project
    Role.find(1).remove_permission!(:add_issues)
    assert_no_difference 'Issue.count' do
      create
    end
    assert_response :unprocessable_content
    assert_equal ['You are not allowed to create or change this absence.'], errors
  end

  def test_create_needs_an_absence_tracker_in_the_absence_project
    @project.trackers.delete(Tracker.find(3))
    assert_no_difference 'Issue.count' do
      create
    end
    assert_response :unprocessable_content
  end

  def test_create_needs_edit_program_board
    @request.session[:user_id] = 3
    assert_no_difference 'Issue.count' do
      create
    end
    assert_response :forbidden
  end

  def test_update_changes_the_dates_with_history
    issue = absence
    assert_difference 'Journal.count' do
      update(issue)
    end

    assert_response :success
    assert_equal [Date.new(2026, 10, 9), Date.new(2026, 10, 13)], issue.reload.then { |i| [i.start_date, i.due_date] }
    assert_equal 2, issue.journals.last.user_id
  end

  def test_update_refuses_what_is_no_absence
    task = Issue.generate!(project: @project, tracker_id: 1, assigned_to_id: 3)
    update(task)
    assert_response :not_found
    assert_not_equal Date.new(2026, 10, 9), task.reload.start_date
  end

  def test_update_refuses_an_absence_the_user_may_not_edit
    Role.find(1).remove_permission!(:edit_issues)
    issue = absence
    update(issue)

    assert_response :unprocessable_content
    assert_equal Date.new(2026, 10, 8), issue.reload.start_date
  end

  def test_update_detects_a_concurrent_change
    issue = absence
    update(issue, lock_version: issue.lock_version - 1)

    assert_response :conflict
    assert_equal Date.new(2026, 10, 8), issue.reload.start_date
  end
end
