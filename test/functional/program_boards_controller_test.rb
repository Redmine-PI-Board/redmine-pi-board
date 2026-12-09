# frozen_string_literal: true

require_relative '../test_helper'

class ProgramBoardsControllerTest < Redmine::ControllerTest
  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
  end

  # Fully configured, so the board shows the grid.
  def get_board
    pi_field = IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true,
                                        trackers: [Tracker.find(2)])
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                                             'team_source' => 'subprojects',
                                             'pi_field_id' => pi_field.id.to_s } do
      get :show, params: { project_id: @project.identifier }
    end
  end

  def test_show
    get :show, params: { project_id: @project.identifier }
    assert_response :success
    assert_select 'h2', text: 'Program board'
    assert_select '#main-menu a.program-board.selected'
  end

  def test_editable_with_edit_permission
    Role.find(1).add_permission!(:edit_program_board)
    get_board
    assert_select '#pi-board:not(.pi-board-readonly)'
  end

  def test_read_only_without_edit_permission
    get_board
    assert_select '#pi-board.pi-board-readonly'
  end

  def test_message_instead_of_grid_without_trackers
    get :show, params: { project_id: @project.identifier }
    assert_select '#pi-board', 0
    assert_select '#pi-board-not-configured', text: /not configured/
    assert_select '#pi-board-not-configured li', text: /feature tracker/
    assert_select '#pi-board-not-configured a', 0  # settings link only for admins
  end

  def test_message_lists_problems_of_the_project_tree
    field = IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red],
                                     trackers: [Tracker.find(1)], projects: [Project.find(2)])
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                                             'team_field_id' => field.id.to_s } do
      get :show, params: { project_id: @project.identifier }
    end
    assert_select '#pi-board-not-configured li', text: /all projects of the board/
  end

  def test_message_names_a_feature_estimate_field_missing_in_a_project
    field = IssueCustomField.create!(name: 'Feature days', field_format: 'float', trackers: [Tracker.find(2)],
                                     projects: [Project.find(2)])
    with_settings plugin_redmine_pi_board: { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                                             'team_source' => 'subprojects', 'feature_estimate_field_id' => field.id.to_s } do
      get :show, params: { project_id: @project.identifier }
    end
    assert_select '#pi-board-not-configured li', text: /feature estimate field for all projects of the board/
  end

  def test_admin_gets_a_link_to_the_settings
    @request.session[:user_id] = 1
    get :show, params: { project_id: @project.identifier }
    assert_select '#pi-board-not-configured a[href=?]', '/settings/plugin/redmine_pi_board'
  end

  def test_forbidden_when_module_disabled
    @project.disable_module!(:program_board)
    get :show, params: { project_id: @project.identifier }
    assert_response :forbidden
  end

  def test_forbidden_without_permission
    Role.find(1).remove_permission!(:view_program_board)
    get :show, params: { project_id: @project.identifier }
    assert_response :forbidden
  end
end
