require_relative '../support/pi_board_backlog_board'

class ProgramBoardsCardFilterTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardBacklogSupport

  def setup
    @request.session[:user_id] = 1
  end

  def params(board, extra = {})
    { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }.merge(extra)
  end

  def card(task) = ".pi-card[data-issue-id='#{task.id}']"

  def test_without_filters_all_cards_are_shown_and_nothing_is_marked
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board)

      assert_select card(open), 1
      assert_select card(closed), 1
      assert_select '.pi-card[data-match]', 0
      assert_select '.pi-card-filter-state', 0
    end
  end

  def test_closed_tasks_can_be_hidden
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board, hide_closed: '1')

      assert_select card(open), 1
      assert_select card(closed), 0
    end
  end

  def test_the_board_can_be_filtered_by_status
    with_backlog_board do |board|
      open = board.task(iteration: 1)
      closed = board.task(iteration: 1, closed: true)

      get :show, params: params(board, statuses: [open.status_id.to_s])

      assert_select card(open), 1
      assert_select card(closed), 0
    end
  end

  def test_an_unknown_status_in_the_address_hides_nothing
    with_backlog_board do |board|
      task = board.task(iteration: 1)

      get :show, params: params(board, statuses: ['999999'])

      assert_select card(task), 1
    end
  end

  def test_a_search_marks_the_matching_cards_and_hides_nothing
    with_backlog_board do |board|
      zopf = board.task(subject: 'Sunday Zopf', iteration: 1)
      other = board.task(subject: 'Brezel', iteration: 1)

      get :show, params: params(board, q: 'zopf')

      assert_select "#{card(zopf)}[data-match=true]", 1
      assert_select card(other), 1
      assert_select "#{card(other)}[data-match]", 0
    end
  end

  def test_a_search_by_number_marks_that_card
    with_backlog_board do |board|
      task = board.task(iteration: 1)
      other = board.task(iteration: 1)

      get :show, params: params(board, q: "##{task.id}")

      assert_select "#{card(task)}[data-match=true]", 1
      assert_select "#{card(other)}[data-match]", 0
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

  def test_the_form_has_the_controls_and_shows_the_choice
    with_backlog_board do |board|
      board.task(iteration: 1)

      get :show, params: params(board, hide_closed: '1', q: 'zopf')

      assert_select "form.pi-board-lane-filter select[name='statuses[]'][multiple]", 1
      assert_select 'input#pi-card-filter-hide-closed[checked]', 1
      assert_select "input#pi-card-filter-search[value='zopf']", 1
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

      get :grid, params: params(board, hide_closed: '1')

      assert_response :success
      assert_select card(open), 1
      assert_select card(closed), 0
    end
  end
end
