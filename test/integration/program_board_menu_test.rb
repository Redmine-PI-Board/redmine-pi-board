# frozen_string_literal: true

require_relative '../test_helper'

# The project menu is checked on the issue list: plugins such as Additionals replace the project overview.
class ProgramBoardMenuTest < Redmine::IntegrationTest
  def setup
    @project = Project.find(1)            # fixture "eCookbook"
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board)  # "Manager"
    log_user('jsmith', 'jsmith')          # Manager in project 1
  end

  def test_menu_entry_shown_with_module_and_permission
    get '/projects/ecookbook/issues'
    assert_select '#main-menu a.program-board', text: 'Program board'
  end

  def test_menu_entry_hidden_when_module_disabled
    @project.disable_module!(:program_board)
    get '/projects/ecookbook/issues'
    assert_select '#main-menu a.program-board', 0
    assert_select '#main-menu a.pi-board-spillovers', 0
  end

  def test_the_spillover_review_has_a_menu_entry_too
    get '/projects/ecookbook/issues'
    assert_select '#main-menu a.pi-board-spillovers[href=?]', '/projects/ecookbook/program_board/spillovers',
                  text: 'Spillovers'
  end

  def test_menu_entry_hidden_without_permission
    Role.find(1).remove_permission!(:view_program_board)
    get '/projects/ecookbook/issues'
    assert_select '#main-menu a.program-board', 0
    assert_select '#main-menu a.pi-board-spillovers', 0
  end
end
