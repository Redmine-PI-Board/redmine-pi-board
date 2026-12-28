# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class BoardCardPanelTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardRequestSupport
  include PiBoardDataSupport
  include PiBoardBacklogSupport

  PI = PiBoardBacklogBoard::PI

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {}) = { project_id: board.project.id, pi: PI }.merge(extra)
  def read_only(board) = board.user_with(:view_issues, :view_program_board).id

  def test_a_card_knows_the_address_of_its_panel
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      get :show, params: params(board)

      assert_includes card_url('panel', task), "/issues/#{task.id}?"
      assert_select '#pi-board-card-panel', 1
    end
  end

  def test_the_panel_shows_the_fields_and_a_link_to_the_issue
    with_backlog_board do |board|
      feature = board.feature
      task = board.task(parent: feature, subject: 'Login', estimate: 16, iteration: 1)

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_response :success
      assert_select "input[name=subject][value='Login']", 1
      assert_select "select[name=parent_issue_id] option[selected][value='#{feature.id}']", 1
      assert_select "input[name=estimated_hours][value='2']", 1
      assert_select 'label[for=pi-panel-estimate]', text: 'Estimate (days)'
      assert_select 'textarea[name=description]', 1
      assert_select "select[name=iteration_id] option[selected][value='#{board.version(1).id}']", 1
      assert_select "a.pi-card-panel__open[href='/issues/#{task.id}']", 1
    end
  end

  def test_the_panel_shows_the_team_assignee_and_status_of_the_card
    with_backlog_board do |board|
      person = board.member
      task = board.task(team: 'Beta', assignee: person, iteration: 1)

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_select "select[name=team_id] option[selected][value='Beta']", 1
      assert_select "select[name=assigned_to_id] option[selected][value='#{person.id}']", 1
      assert_select "select[name=status_id] option[selected][value='#{task.status_id}']", 1
    end
  end

  # Redmine's estimated remaining time is shown but not changed: it follows the % done.
  def test_the_panel_shows_redmines_estimated_remaining_time_read_only
    with_backlog_board do |board|
      task = board.task(estimate: 16, iteration: 1)
      task.update!(done_ratio: 50)

      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => 'estimated_remaining_hours')) do
        request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)
      end

      assert_select "input[name=remaining][value='1'][readonly][aria-describedby=pi-panel-remaining-hint]", 1
      assert_select 'em#pi-panel-remaining-hint', text: /Computed by Redmine from the estimated time and the % done/
    end
  end

  def test_the_panel_offers_a_remaining_estimate_field_for_editing
    with_backlog_board do |board|
      field = IssueCustomField.create!(name: 'Remaining', field_format: 'float', is_for_all: true, trackers: Tracker.all)
      task = board.task(estimate: 16, iteration: 1)

      with_settings(plugin_redmine_pi_board: board.settings.merge('remaining_estimate_field_id' => field.id.to_s)) do
        request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)
      end

      assert_select 'input[name=remaining]:not([readonly])', 1
      assert_select 'label[for=pi-panel-remaining]', text: 'Remaining estimate (days)'
      assert_select '#pi-panel-remaining-hint', 0
    end
  end

  def test_the_panel_has_no_remaining_estimate_without_one
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_select 'input[name=remaining]', 0
    end
  end

  def test_the_panel_lists_the_dependencies_of_the_card
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_select '.pi-deps', 1
    end
  end

  def test_only_the_statuses_redmine_allows_are_offered
    with_backlog_board do |board|
      task = board.task
      # Redmine's fixture workflow allows every status from "New"; take one away so the list must leave it out.
      WorkflowTransition.where(tracker_id: task.tracker_id, old_status_id: task.status_id, new_status_id: 6).delete_all
      allowed = task.new_statuses_allowed_to(User.current).map(&:id) | [task.status_id]

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      offered = css_select('select[name=status_id] option').map { |option| option['value'].to_i }
      assert_not_includes offered, 6
      assert_equal allowed.sort, offered.sort
    end
  end

  def test_read_only_users_see_the_panel_without_the_means_to_change_it
    with_backlog_board do |board|
      task = board.task(subject: 'Login')
      @request.session[:user_id] = read_only(board)

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_response :success
      assert_select "input[name=subject][readonly]", 1
      assert_select 'form.pi-card-panel__form button[type=submit]', 0
    end
  end

  def test_the_panel_offers_no_delete
    with_backlog_board do |board|
      task = board.task

      request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

      assert_select 'form.pi-card-panel__form [name=delete], .pi-card-panel__form .icon-del', 0
    end
  end

  def test_saving_changes_the_issue
    with_backlog_board do |board|
      task = board.task(subject: 'Old')

      request_to PiBoardCardsController, :patch, :update, params: params(board, id: task.id, subject: 'New', estimated_hours: '2',
                                                 lock_version: task.lock_version)

      assert_response :success
      assert_equal ['New', 16.0], [Issue.find(task.id).subject, Issue.find(task.id).estimated_hours]
    end
  end

  def test_a_stale_card_is_answered_with_a_conflict
    with_backlog_board do |board|
      task = board.task
      stale = task.lock_version
      Issue.where(id: task.id).update_all('lock_version = lock_version + 1')

      request_to PiBoardCardsController, :patch, :update, params: params(board, id: task.id, subject: 'New', lock_version: stale)

      assert_response :conflict
    end
  end

  def test_saving_needs_the_edit_permission
    with_backlog_board do |board|
      task = board.task(subject: 'Old')
      @request.session[:user_id] = read_only(board)

      request_to PiBoardCardsController, :patch, :update, params: params(board, id: task.id, subject: 'New')

      assert_response :forbidden
      assert_equal 'Old', Issue.find(task.id).subject
    end
  end

  # Review fix: a text that is no number of days was saved as an estimate of 0.
  def test_an_estimate_that_is_no_number_is_refused
    with_backlog_board do |board|
      task = board.task(subject: 'Old', estimate: 16)

      request_to PiBoardCardsController, :patch, :update, params: params(board, id: task.id, estimated_hours: 'two', lock_version: task.lock_version)

      assert_response :unprocessable_content
      assert_equal 16.0, Issue.find(task.id).estimated_hours
    end
  end

  def test_the_current_person_is_in_the_list_without_a_lane
    with_backlog_board do |board|
      with_settings(issue_group_assignment: '1') do
        group = Group.generate!
        User.add_to_project(group, board.project, Role.find(1))
        task = board.task(assignee: group)

        request_to PiBoardCardsController, :get, :show, params: params(board, id: task.id)

        assert_select "#pi-panel-assignee option[selected][value='#{group.id}']", 1
      end
    end
  end

  def test_an_estimate_with_more_than_two_decimals_is_refused_with_the_reason
    with_backlog_board do |board|
      task = board.task(estimate: 8, iteration: 1)

      [{ estimated_hours: '0.333' }, { remaining: '0,333' }].each do |typed|
        request_to PiBoardCardsController, :patch, :update, params: params(board, typed.merge(id: task.id, lock_version: task.lock_version))

        assert_response :unprocessable_content
        assert_includes response.body, I18n.t(:text_pi_board_days_too_fine)
      end
      assert_equal 8.0, task.reload.estimated_hours
    end
  end
end
