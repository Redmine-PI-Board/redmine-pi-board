require_relative '../test_helper'

class ProgramBoardsControllerTest < Redmine::ControllerTest
  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    @request.session[:user_id] = 2        # jsmith, Manager in project 1
  end

  def test_show
    get :show, params: { project_id: @project.identifier }
    assert_response :success
    assert_select 'h2', text: 'Program board'
    assert_select '#main-menu a.program-board.selected'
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
