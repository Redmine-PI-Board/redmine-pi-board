# frozen_string_literal: true

require_relative '../support/pi_board_request_support'
require_relative '../support/pi_board_data_support'
require_relative '../test_helper'

# What the board answers when nobody is signed in any more, and to a page that was open while its user signed in again.
class BoardLoginTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardRequestSupport

  def setup
    @project = Project.find(1)
    @project.enable_module!(:program_board)
    Role.find(1).add_permission!(:view_program_board, :edit_program_board) # "Manager"
    @request.session[:user_id] = 2 # jsmith, Manager in project 1
    @iteration, @next = ['2026-10-18', '2026-11-01'].map.with_index(1) do |due, number|
      Version.create!(project: @project, name: "2026-PI4-I#{number}", effective_date: due)
    end
    @task = Issue.generate!(project: @project, tracker_id: 1, fixed_version: @iteration)
    @settings = { 'tracker_roles' => { '1' => 'task', '2' => 'feature' },
                  'team_field_id' => IssueCustomField.create!(name: 'Team', field_format: 'list', possible_values: %w[Red], is_for_all: true).id.to_s,
                  'pi_field_id' => IssueCustomField.create!(name: 'PI', field_format: 'string', is_for_all: true).id.to_s }
  end

  # A request to the board as its scripts send it.
  def ask(controller, verb, action, xhr: true, **params)
    with_settings(plugin_redmine_pi_board: @settings) do
      request_to controller, verb, action, xhr: xhr, params: { project_id: @project.identifier, pi: '2026-PI4', **params }
    end
  end

  # Moves the task to the next iteration.
  def move(**)
    ask(PiBoardCardPlacesController, :patch, :update, card_id: @task.id, team_id: '', iteration_id: @next.id, **)
  end

  def with_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  def test_a_script_without_a_login_is_told_so
    @request.session.delete(:user_id)
    @request.headers['Accept'] = 'application/json' # to which Redmine answers 403
    move
    assert_response :unauthorized
    ask(ProgramBoardsController, :post, :grid)
    assert_response :unauthorized

    @request.headers['Accept'] = 'text/html'
    ask(PiBoardCardsController, :get, :show, id: @task.id)
    assert_response :unauthorized
  end

  def test_a_page_without_a_login_leads_to_the_login_page
    @request.session.delete(:user_id)
    ask(ProgramBoardsController, :get, :show, xhr: false)
    assert_redirected_to %r{/login\?back_url=.*program_board}
  end

  # As from a page that was open while its user signed in again in another tab.
  def test_a_change_with_the_token_of_an_earlier_login_is_refused_and_signs_nobody_out
    @request.cookies['autologin'] = 'stay logged in'
    @request.headers['X-CSRF-Token'] = 'of an earlier login'
    with_forgery_protection { move }

    assert_response :unauthorized
    assert_equal @iteration, @task.reload.fixed_version
    assert_equal 2, session[:user_id]
    assert_equal 'stay logged in', cookies['autologin']
  end

  # Without the header of a script, which is all another website can send.
  def test_a_form_with_a_wrong_token_is_refused_as_everywhere_in_redmine
    with_forgery_protection { move(xhr: false) }

    assert_response :unprocessable_content
    assert_equal @iteration, @task.reload.fixed_version
    assert_nil session[:user_id]
  end
end
