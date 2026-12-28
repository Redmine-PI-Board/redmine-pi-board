# frozen_string_literal: true

require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_backlog_board'

class BoardCardFilterTest < Redmine::ControllerTest
  include PiBoardDataSupport
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def test_without_filters_all_cards_are_shown_and_nothing_is_marked
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board)

      assert card_data(open)
      assert card_data(closed)
      assert_empty board_data['cards'].values.select { |card| card['match'] }
      assert_select '.pi-card-filter-state', 0
    end
  end

  def test_closed_tasks_can_be_hidden
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board, hide_closed: '1')

      assert card_data(open)
      assert_nil card_data(closed)
    end
  end

  def test_the_board_can_be_filtered_by_status
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board, statuses: [open.status_id.to_s])

      assert card_data(open)
      assert_nil card_data(closed)
    end
  end

  def test_an_unknown_status_in_the_address_hides_nothing
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      get :show, params: params(board, statuses: ['999999'])

      assert card_data(task)
    end
  end

  def test_a_search_marks_the_matching_cards_and_hides_nothing
    with_backlog_board do |board|
      zopf = board.task(subject: 'Sunday Zopf', iteration: 1)
      other = board.task(subject: 'Brezel', iteration: 1)

      get :show, params: params(board, q: 'zopf')

      assert card_data(zopf)['match']
      assert card_data(other)
      assert_not card_data(other)['match']
    end
  end

  def test_a_search_by_number_marks_that_card
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      other = board.task(iteration: 1)

      get :show, params: params(board, q: "##{task.id}")

      assert card_data(task)['match']
      assert_not card_data(other)['match']
    end
  end

  def test_a_search_without_a_match_says_so
    with_backlog_board do |board|
      board.task(subject: 'Zopf', iteration: 1)

      get :show, params: params(board, q: 'nothing like it')

      assert_select 'p.nodata', text: I18n.t(:text_pi_board_card_filter_no_match)
    end
  end

  def test_active_filters_are_shown_with_one_link_that_resets_them
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: params(board, hide_closed: '1', q: 'zopf')

      assert_select '.pi-card-filter-state', 1
      link = css_select('.pi-card-filter-state__reset').first['href']
      assert_no_match(/hide_closed|statuses|[?&]q=/, link)
    end
  end

  def test_the_active_filters_name_the_statuses_the_hidden_closed_tasks_and_the_search
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      get :show, params: params(board, statuses: [task.status_id.to_s], hide_closed: '1', q: 'zopf')

      assert_select '.pi-card-filter-state' do
        assert_select 'span', text: I18n.t(:label_pi_board_card_filter_status, names: task.status.name)
        assert_select 'span', text: I18n.t(:label_pi_board_card_filter_hide_closed)
        assert_select 'span', text: I18n.t(:label_pi_board_card_filter_search, term: 'zopf')
        assert_select 'a.pi-card-filter-state__reset', 1
      end
    end
  end

  def test_the_form_has_the_controls_and_shows_the_choice
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: params(board, hide_closed: '1', q: 'zopf')

      assert_select "form.pi-board-lane-filter #pi-card-filter-statuses input[type=checkbox][name='statuses[]']", minimum: 1
      assert_select 'input#pi-card-filter-hide-closed[checked]', 1
      assert_select "input#pi-card-filter-search[value='zopf']", 1
      assert_select "#pi-card-filter-count[data-count='%{current} of %{count}']", 1 # Filled by the script
    end
  end

  def test_the_pi_selector_and_the_refresh_keep_the_filters
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: params(board, hide_closed: '1', q: 'zopf')

      assert_select "form.pi-board-selector input[name=hide_closed][value='1']", 1
      assert_select "form.pi-board-selector input[name=q][value='zopf']", 1
      assert_select "#pi-board[data-grid-url*='hide_closed=1']", 1
    end
  end

  def test_the_refreshed_grid_honours_the_filters
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      post :grid, params: params(board, hide_closed: '1')

      assert_response :success
      assert card_data(open)
      assert_nil card_data(closed)
    end
  end
end
