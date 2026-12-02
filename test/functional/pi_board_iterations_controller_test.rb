# frozen_string_literal: true

require_relative '../test_helper'

# Administration › PI Board calendar: administrators maintain the iterations of
# the plugin's own calendar.
class PiBoardIterationsControllerTest < Redmine::ControllerTest
  tests PiBoardIterationsController

  def setup
    @request.session[:user_id] = 1        # admin
    @first = PiBoardIteration.create!(pi: '2026-PI4', number: 1, start_date: '2026-11-02', end_date: '2026-11-13')
    @second = PiBoardIteration.create!(pi: '2026-PI4', number: 2, end_date: '2026-11-27', locked: true)
  end

  def teardown
    Setting.clear_cache
  end

  def test_only_administrators_may_maintain_the_calendar
    @request.session[:user_id] = 2        # jsmith, no administrator
    get :index
    assert_response :forbidden
    post :create, params: { pi_board_iteration: { pi: '2026-PI5', number: 1, end_date: '2027-01-22' } }
    assert_response :forbidden
    delete :destroy, params: { id: @first.id }
    assert_response :forbidden
    assert PiBoardIteration.exists?(@first.id)
  end

  # The list states the defaults: a blank start date is the day after the previous iteration.
  def test_lists_the_iterations_by_pi_with_their_dates
    with_settings plugin_redmine_pi_board: { 'iteration_calendar' => 'plugin' } do
      get :index
    end
    assert_response :success
    assert_select 'h3', text: '2026-PI4'
    assert_select "table[data-pi='2026-PI4'] tbody tr", 2
    assert_select "tr#pi-board-iteration-#{@first.id} td.name a[href=?]", "/pi_board/iterations/#{@first.id}/edit",
                  text: '2026-PI4-I1'
    assert_select "tr#pi-board-iteration-#{@second.id} td.start", text: %r{11/14/2026}
    assert_select "tr#pi-board-iteration-#{@second.id} td.start em", text: '(the day after the previous iteration)'
    assert_select "tr#pi-board-iteration-#{@first.id} td.start em", 0
    assert_select '#pi-board-calendar-unused', 0
    assert_select '#admin-menu a.pi-board-iterations.selected'
  end

  def test_says_when_the_boards_do_not_use_the_calendar
    get :index
    assert_select '#pi-board-calendar-unused a[href=?]', '/settings/plugin/redmine_pi_board'
  end

  def test_an_empty_calendar_says_so
    PiBoardIteration.delete_all
    get :index
    assert_select 'p.nodata'
  end

  def test_a_new_iteration_follows_the_last_one_of_its_pi
    get :new, params: { pi: '2026-PI4' }
    assert_response :success
    assert_select "input[name='pi_board_iteration[pi]'][value='2026-PI4']"
    assert_select "input[name='pi_board_iteration[number]'][value='3']"

    get :new
    assert_select "input[name='pi_board_iteration[number]'][value='1']"
  end

  def test_create
    post :create, params: { pi_board_iteration: { pi: '2026-PI5', number: '1', start_date: '2027-01-11',
                                                  end_date: '2027-01-22', locked: '0' } }
    assert_redirected_to '/pi_board/iterations'
    created = PiBoardIteration.find_by!(pi: '2026-PI5')
    assert_equal [1, Date.new(2027, 1, 11), Date.new(2027, 1, 22), false],
                 [created.number, created.start_date, created.end_date, created.locked]
    assert_equal 'Successful creation.', flash[:notice]
  end

  def test_create_shows_what_is_wrong
    post :create, params: { pi_board_iteration: { pi: '2026-PI4', number: '1', end_date: '' } }
    assert_response :unprocessable_content
    assert_select '#errorExplanation li', text: 'Iteration number has already been taken'
    assert_select '#errorExplanation li', text: "End date cannot be blank"
  end

  def test_edit_and_update
    get :edit, params: { id: @second.id }
    assert_response :success
    assert_select "input[name='pi_board_iteration[locked]'][checked]"

    patch :update, params: { id: @second.id, pi_board_iteration: { start_date: '2026-11-16', locked: '0' } }
    assert_redirected_to '/pi_board/iterations'
    assert_equal [Date.new(2026, 11, 16), false], [@second.reload.start_date, @second.locked]
  end

  def test_update_shows_what_is_wrong
    patch :update, params: { id: @first.id, pi_board_iteration: { end_date: '2026-11-01' } }
    assert_response :unprocessable_content
    assert_select '#errorExplanation li', text: 'End date must be greater than start date'
  end

  # The capacities entered for the iteration go with it; issues keep their field values.
  def test_destroy_removes_the_iteration_and_its_capacities
    PiBoardCapacity.create!(user_id: 2, pi_board_iteration: @first, days: 8)
    delete :destroy, params: { id: @first.id }
    assert_redirected_to '/pi_board/iterations'
    assert_not PiBoardIteration.exists?(@first.id)
    assert_equal 0, PiBoardCapacity.count
  end

  def test_an_unknown_iteration_is_not_found
    get :edit, params: { id: 0 }
    assert_response :not_found
  end
end
