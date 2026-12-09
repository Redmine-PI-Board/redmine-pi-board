# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'
require_relative '../support/pi_board_people_support'

class BoardLayoutTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardDataSupport
  include PiBoardBacklogSupport
  include PiBoardPeopleSupport

  def setup
    @request.session[:user_id] = 1
  end

  def test_the_board_offers_the_switch_for_compact_cards_and_the_hint_for_the_rows
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select 'select#pi-board-level[data-lane-title]', 1
      assert_select 'select#pi-board-level option[value=compact]', text: I18n.t(:label_pi_board_level_compact)
    end
  end

  def test_the_choice_is_made_in_the_browser_so_the_server_sends_no_compact_board
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '#pi-board.pi-board--compact', 0
    end
  end

  # Collapsing a row is tested in test/system: a row is its header and a cell per iteration.
  def test_every_row_has_a_cell_per_iteration
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')

      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_not_empty lane_rows
      lane_rows.each { |row| assert_equal board_data['columns'].size, row['cells'].size }
    end
  end

  def test_the_board_names_its_project_and_offers_collapse_all_and_expand_all
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select 'select#pi-board-level[data-project-id=?]', board.project.id.to_s
      assert_select 'button#pi-board-collapse-all', 1
      assert_select 'button#pi-board-expand-all', 1
    end
  end

  # The message box under the toolbar has a button that closes it.
  def test_the_message_box_has_a_close_button
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-message-bar .pi-board-message[role=alert] + button.pi-board-message__close[aria-label]', 1
    end
  end

  def test_the_toolbar_has_the_focus_button_and_the_menu_for_capacity_and_spillovers
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-toolbar button#pi-board-focus', 1
      assert_select '.pi-board-toolbar button.pi-side-open[aria-controls=pi-board-side]', 1 # The panel button
      assert_select '.pi-board-toolbar .pi-menu--more a', 3
      assert_select '.pi-board-toolbar .pi-menu--more a[href$=?]', '/program_board/summary'
    end
  end

  # One toolbar holds PI, view, filters, search, card size, Lines, refresh, focus and the "More" menu; the
  # page has no list box and no Filter button.
  def test_one_toolbar_holds_every_control_and_the_page_has_no_list_box_or_filter_button
    with_backlog_board do |board|
      with_people(board, 'Alpha') do |anna|
        board.task(iteration: 1, team: 'Alpha', assignee: anna) # the status menu lists the statuses of the cards
        Role.find(1).add_permission!(:view_program_board, :edit_program_board) # "Only me" is offered to someone with a lane
        @request.session[:user_id] = anna.id
        get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, lanes: 'people' }

        assert_select '.pi-board-toolbar' do
          assert_select 'select#pi'
          assert_select '.pi-board-lane-switch a', 2
          %w[pi-lane-filter-teams pi-lane-filter-people pi-card-filter-statuses].each do |menu|
            assert_select "details.pi-menu##{menu} input[type=checkbox]", minimum: 1
          end
          assert_select 'a.pi-board-lane-filter__me'
          assert_select 'input#pi-card-filter-search'
          assert_select 'select#pi-board-level'
          assert_select 'select#pi-board-lines-mode'
          assert_select 'button.pi-board-refresh + .pi-board-updated time'
          assert_select 'button#pi-board-focus'
          assert_select '.pi-menu--more a', text: /Capacity|Spillovers|PI summary/, count: 3
        end
        assert_select 'select[multiple]', 0
        assert_select ':not(noscript) > input[type=submit][value=?]', I18n.t(:label_pi_board_filter_apply), 0 # only without JavaScript
        assert_select '.pi-board-legend', 0

        get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI, lanes: 'people', teams: ['Alpha'] }
        assert_select '.pi-board-toolbar a', text: I18n.t(:label_pi_board_filter_reset)
      end
    end
  end
end
