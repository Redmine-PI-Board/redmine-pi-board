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

  # jsmith is Manager, who may select the modules of the project.
  def test_the_module_is_enabled_in_the_project_settings
    @project.disable_module!(:program_board)

    get '/projects/ecookbook/settings'
    assert_select '#project_modules label', text: /Program board/ do
      assert_select 'input[type=checkbox][value=program_board]:not([checked])'
    end

    patch '/projects/ecookbook', params: { project: { enabled_module_names: @project.reload.enabled_module_names + ['program_board'] } }
    assert Project.find(1).module_enabled?(:program_board)
    get '/projects/ecookbook/issues'
    assert_select '#main-menu a.program-board', text: 'Program board'
  end

  def test_the_board_pages_are_forbidden_when_the_module_is_disabled
    Role.find(1).add_permission!(:manage_capacity)
    @project.disable_module!(:program_board)

    %w[program_board program_board/spillovers program_board/summary program_board/capacity].each do |page|
      get "/projects/ecookbook/#{page}"
      assert_response :forbidden, page
    end
    post '/projects/ecookbook/program_board/grid'
    assert_response :forbidden
  end
end
