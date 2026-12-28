# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_data_support'
require_relative '../test_helper'

class BoardMoveTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board)  # "Manager"
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
    @team = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red Blue],
                                     is_for_all: true, trackers: [Tracker.find(1)])
    @pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                         trackers: [Tracker.find(2)])
    @i1 = Version.create!(project: @project, name: '2026-PI4-I1', effective_date: '2026-10-18', sharing: 'descendants')
    @i2 = Version.create!(project: @project, name: '2026-PI4-I2', effective_date: '2026-11-01', sharing: 'descendants')
    @task = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @i1, estimated_hours: 5,
                            custom_field_values: { @team.id => 'Red' })
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                  'team_field_id' => @team.id.to_s, 'pi_field_id' => @pi_field.id.to_s }
  end

  def move(issue: @task, team: 'Red', iteration: @i1, pi: '2026-PI4', lock_version: nil, **extra)
    with_settings(plugin_redmine_pi_board: @settings) do
      request_to PiBoardCardPlacesController, :patch, :update, params: { project_id: @project.identifier, card_id: issue.id, pi: pi, lock_version: lock_version,
                             team_id: team.to_s, iteration_id: iteration&.id.to_s, **extra }, xhr: true
    end
  end

  def team_of(issue)
    issue.reload.custom_field_value(@team)
  end

  def test_move_to_another_iteration_and_team_is_a_normal_issue_change
    move team: 'Blue', iteration: @i2
    assert_response :success
    assert_equal @i2, @task.reload.fixed_version
    assert_equal 'Blue', team_of(@task)

    journal = @task.journals.last
    assert_equal User.find(2), journal.user
    assert_equal %w[fixed_version_id], journal.details.where(property: 'attr').map(&:prop_key)
    assert_equal [@team.id.to_s], journal.details.where(property: 'cf').map(&:prop_key)
  end

  def test_move_of_a_card_changed_in_the_meantime_is_refused
    loaded = @task.lock_version
    @task.reload.update!(subject: 'Changed by someone else')
    move iteration: @i2, lock_version: loaded
    assert_response :conflict
    assert_match(/updated by an other user/, response.parsed_body['errors'].first)
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_move_with_the_current_lock_version_succeeds
    move iteration: @i2, lock_version: @task.reload.lock_version
    assert_response :success
    assert_equal @i2, @task.reload.fixed_version
  end

  def test_move_to_unplanned_removes_the_target_version
    move iteration: nil
    assert_response :success
    assert_nil @task.reload.fixed_version
  end

  def test_move_to_no_team_clears_the_team
    move team: ''
    assert_response :success
    assert_equal '', team_of(@task).to_s
  end

  def test_move_into_locked_iteration_is_refused
    @i2.update!(status: 'locked')
    move iteration: @i2
    assert_response :unprocessable_content
    assert_match(/locked/, response.parsed_body['errors'].first)
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_redmine_validation_errors_are_returned
    WorkflowPermission.create!(role_id: 1, tracker_id: 1, old_status_id: @task.status_id,
                               field_name: 'due_date', rule: 'required')
    move iteration: @i2
    assert_response :unprocessable_content
    assert_includes response.parsed_body['errors'], 'Due date cannot be blank'
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_read_only_field_is_refused_instead_of_silently_skipped
    WorkflowPermission.create!(role_id: 1, tracker_id: 1, old_status_id: @task.status_id,
                               field_name: 'fixed_version_id', rule: 'readonly')
    move iteration: @i2
    assert_response :unprocessable_content
    assert_match(/not allowed/, response.parsed_body['errors'].first)
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_needs_redmine_edit_permission_on_the_issue
    Role.find(1).remove_permission!(:edit_issues)
    move iteration: @i2
    assert_response :unprocessable_content
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_needs_edit_program_board
    Role.find(1).remove_permission!(:edit_program_board)
    move iteration: @i2
    assert_response :forbidden
    assert_equal @i1, @task.reload.fixed_version
  end

  def test_only_tasks_of_the_board_can_be_moved
    feature = Issue.generate!(project: @project, tracker_id: 2, fixed_version: @i1)
    move issue: feature, iteration: @i2
    assert_response :not_found
    assert_equal @i1, feature.reload.fixed_version
  end

  def test_unknown_cell_is_refused
    move team: 'Green'
    assert_response :unprocessable_content
    move iteration: Version.find(3)        # no iteration of the PI
    assert_response :unprocessable_content
  end

  def test_move_to_a_subproject_team_changes_the_project
    @settings = @settings.merge('team_source' => 'subprojects')
    @request.session[:user_id] = 1        # admin: may move issues to every project
    move team: '3'
    assert_response :success
    assert_equal 3, @task.reload.project_id
    assert_equal @i1, @task.fixed_version
  end

  # Subprojects as teams: the task is assigned to jsmith, who is a member of the board's project
  # but not of "eCookbook Subproject 1" (project 3), the team the admin moves it to.
  def with_subproject_teams
    @settings = @settings.merge('team_source' => 'subprojects')
    @request.session[:user_id] = 1        # admin: may move issues to every project
    @task.update!(assigned_to: User.find(2))
    @newcomer = User.generate!(firstname: 'Nina', lastname: 'Newcomer')
    User.add_to_project(@newcomer, Project.find(3), Role.find(2)) # "Developer", may be assigned
    yield
  end

  def test_a_move_to_a_subproject_team_keeps_an_assignee_who_may_be_assigned_there
    with_subproject_teams do
      User.add_to_project(User.find(2), Project.find(3), Role.find(2))
      move team: '3'
      assert_response :success
      assert_equal [3, 2], @task.reload.values_at(:project_id, :assigned_to_id)
    end
  end

  def test_a_move_to_a_subproject_team_asks_for_an_assignee_who_cannot_stay_and_changes_nothing
    with_subproject_teams do
      assert_no_difference 'Journal.count' do
        move team: '3', iteration: @i2
      end
      assert_response :unprocessable_content
      answer = response.parsed_body
      assert_equal [I18n.t(:text_pi_board_assignee_cannot_stay, name: 'John Smith', team: 'eCookbook Subproject 1')], answer['errors']
      assert_equal [{ 'id' => @newcomer.id, 'name' => 'Nina Newcomer' }], answer['assignees']
      assert_equal [1, 2, @i1.id], @task.reload.values_at(:project_id, :assigned_to_id, :fixed_version_id)
    end
  end

  # The side panel: its form has the assignee field, so it gets the message and no list.
  def edit_in_panel(**fields)
    with_settings(plugin_redmine_pi_board: @settings) do
      request_to PiBoardCardsController, :patch, :update, params: { project_id: @project.identifier, id: @task.id, pi: '2026-PI4', **fields }, xhr: true
    end
  end

  def test_a_team_changed_in_the_side_panel_is_refused_while_the_assignee_cannot_stay
    with_subproject_teams do
      assert_no_difference 'Journal.count' do
        edit_in_panel team_id: '3', assigned_to_id: '2', subject: 'Renamed'
      end
      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_assignee_cannot_stay, name: 'John Smith', team: 'eCookbook Subproject 1')], response.parsed_body['errors']
      assert_equal [1, 2], @task.reload.values_at(:project_id, :assigned_to_id)
    end
  end

  def test_a_team_changed_in_the_side_panel_is_saved_with_another_assignee_or_none
    with_subproject_teams do
      edit_in_panel team_id: '3', assigned_to_id: @newcomer.id.to_s
      assert_response :success
      assert_equal [3, @newcomer.id], @task.reload.values_at(:project_id, :assigned_to_id)

      @task.update!(project: @project, assigned_to: User.find(2))
      edit_in_panel team_id: '3', assigned_to_id: ''
      assert_response :success
      assert_equal [3, nil], @task.reload.values_at(:project_id, :assigned_to_id)
    end
  end

  def test_the_chosen_assignee_is_saved_with_the_move_in_one_change
    with_subproject_teams do
      assert_difference 'Journal.count', 1 do
        move team: '3', iteration: @i2, assignee_id: @newcomer.id.to_s
      end
      assert_response :success
      assert_equal [3, @newcomer.id, @i2.id], @task.reload.values_at(:project_id, :assigned_to_id, :fixed_version_id)
      assert_equal %w[assigned_to_id fixed_version_id project_id], @task.journals.last.details.map(&:prop_key).sort
    end
  end

  def test_the_task_can_be_moved_unassigned_instead
    with_subproject_teams do
      move team: '3', assignee_id: ''
      assert_response :success
      assert_equal 3, @task.reload.project_id
      assert_nil @task.assigned_to_id
    end
  end

  def test_a_chosen_assignee_who_cannot_be_assigned_in_the_team_is_refused
    with_subproject_teams do
      move team: '3', assignee_id: '3'    # dlopper: no member of project 3
      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_assignee_forbidden, name: 'Dave Lopper')], response.parsed_body['errors']
      assert_nil response.parsed_body['assignees']
      assert_equal [1, 2], @task.reload.values_at(:project_id, :assigned_to_id)
    end
  end

  # Who may not change the task learns that, not who could be assigned in the team.
  def test_a_user_who_may_not_change_the_task_gets_no_question
    with_subproject_teams do
      @request.session[:user_id] = 2      # jsmith
      Role.find(1).remove_permission!(:edit_issues)
      move team: '3'
      assert_response :unprocessable_content
      assert_equal [I18n.t(:text_pi_board_move_forbidden)], response.parsed_body['errors']
      assert_nil response.parsed_body['assignees']
      assert_equal 1, @task.reload.project_id
    end
  end

  # With a team field the task stays in its project, so its assignee stays too.
  def test_a_move_to_a_team_of_the_team_field_keeps_the_assignee
    @task.update!(assigned_to: User.find(2))
    move team: 'Blue'
    assert_response :success
    assert_equal ['Blue', 2], [team_of(@task), @task.assigned_to_id]
  end

  def test_grid_alone_for_refreshing
    task = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @i2,
                           custom_field_values: { @team.id => 'Blue' })
    with_settings(plugin_redmine_pi_board: @settings) do
      post :grid, params: { project_id: @project.identifier, pi: '2026-PI4' }, xhr: true
    end
    assert_response :success
    assert_equal 'application/json', response.media_type
    assert_equal ['Blue', @i2.id.to_s], cell_of(task).values_at('team_id', 'iteration_id')
    assert_equal "#{@task.lock_version}-0", card_data(@task)['lock_version'] # it has no history yet
  end

  def test_grid_of_an_unknown_pi
    with_settings(plugin_redmine_pi_board: @settings) do
      post :grid, params: { project_id: @project.identifier, pi: '1999-PI1' }, xhr: true
    end
    assert_response :not_found
  end

  # The refresh of a board that shows an earlier answer ({ 'seen', 'stamps' }); returns the answer.
  def refresh_grid(shown = { 'stamps' => {} })
    with_settings(plugin_redmine_pi_board: @settings) do
      post :grid, params: { project_id: @project.identifier, pi: '2026-PI4', seen: shown['seen'] }, body: shown['stamps'].to_json, xhr: true
    end
    JSON.parse(response.body) if response.body.present?
  end

  def test_grid_answers_nothing_while_the_board_is_current
    shown = refresh_grid
    assert_includes shown['stamps'].keys, "card-#{@task.id}"

    refresh_grid(shown)
    assert_response :no_content

    @task.reload.update!(subject: 'Changed in Redmine')
    refresh_grid(shown)
    assert_response :success
    assert_equal 'Changed in Redmine', JSON.parse(response.body)['parts']["card-#{@task.id}"]['subject']
  end

  # The page names its release; after an update of the plugin the server's is another one.
  def test_a_page_from_another_release_is_told_to_load_itself_again
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
      release = css_select('#pi-board').first['data-grid-url'][/release=([^&]+)/, 1]

      { release => 'stamps', '1.9.0' => 'reload' }.each do |named, answer|
        post :grid, params: { project_id: @project.identifier, pi: '2026-PI4', release: named }, xhr: true
        assert_includes JSON.parse(response.body).keys, answer
      end
    end
  end

  # As from a board that was left open while its user signed in again.
  def test_a_refresh_with_an_old_token_is_answered_and_signs_nobody_out
    ActionController::Base.allow_forgery_protection = true

    assert refresh_grid
    assert_equal 2, session[:user_id]
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def test_board_polls_at_the_configured_interval
    @settings['refresh_interval'] = '15'
    with_settings(plugin_redmine_pi_board: @settings) do
      get :show, params: { project_id: @project.identifier, pi: '2026-PI4' }
    end
    assert_select '#pi-board[data-refresh-interval="15"][data-grid-url]'
    assert_select '.pi-board-updated time'
  end
end
