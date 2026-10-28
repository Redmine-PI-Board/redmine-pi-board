require_relative '../test_helper'

class ProgramBoardMenuTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :enabled_modules

  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    log_user('jsmith', 'jsmith')          # Manager in project 1
  end

  def test_menu_entry_shown_with_module_and_permission
    get '/projects/ecookbook'
    assert_select '#main-menu a.program-board', text: 'Program board'
  end

  def test_menu_entry_hidden_when_module_disabled
    @project.disable_module!(:program_board)
    get '/projects/ecookbook'
    assert_select '#main-menu a.program-board', 0
  end

  def test_menu_entry_hidden_without_permission
    Role.find(1).remove_permission!(:view_program_board)
    get '/projects/ecookbook'
    assert_select '#main-menu a.program-board', 0
  end
end
