require_relative '../test_helper'

class ProgramBoardsMoveTest < Redmine::ControllerTest
  tests ProgramBoardsController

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

  def move(issue: @task, team: 'Red', iteration: @i1, pi: '2026-PI4')
    with_settings(plugin_redmine_pi_board: @settings) do
      patch :move, params: { project_id: @project.identifier, issue_id: issue.id, pi: pi,
                             team_id: team.to_s, iteration_id: iteration&.id.to_s }, xhr: true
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

  def test_answers_with_the_loads_of_both_cells
    move team: 'Blue', iteration: @i2
    cells = response.parsed_body['cells']
    assert_equal [['Red', @i1.id.to_s], ['Blue', @i2.id.to_s]], cells.map { |c| [c['team_id'], c['iteration_id']] }
    assert_match '0:00 h', cells.first['html']
    assert_match '5:00 h', cells.last['html']
  end

  def test_move_to_unplanned_removes_the_target_version
    move iteration: nil
    assert_response :success
    assert_nil @task.reload.fixed_version
    assert_equal 1, response.parsed_body['cells'].size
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
end
