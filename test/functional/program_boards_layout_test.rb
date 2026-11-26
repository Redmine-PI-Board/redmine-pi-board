# frozen_string_literal: true

require_relative '../support/pi_board_backlog_board'
require_relative '../support/pi_board_data_support'

class ProgramBoardsLayoutTest < Redmine::ControllerTest
  tests ProgramBoardsController
  include PiBoardDataSupport
  include PiBoardBacklogSupport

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

  # Several boxes, one reload: the boxes of a filter menu do not submit on their own, the menu's "Apply" does.
  def test_a_filter_menu_applies_with_its_button
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '#pi-lane-filter-teams input[type=checkbox][data-pi-board-autosubmit]', 0
      assert_select '#pi-lane-filter-teams input[type=submit].pi-menu__apply', 1
      assert_select '#pi-lane-filter-teams [data-pi-menu-tick=all]', 1
      assert_select '#pi-lane-filter-teams [data-pi-menu-tick=none]', 1
      assert_select 'details.pi-menu.pi-menu--active#pi-lane-filter-teams', 0
      assert_select '#pi-lane-filter-teams .pi-menu__count', text: 'all'
    end
  end

  # PB-218: the message box under the toolbar has a button that closes it.
  def test_the_message_box_has_a_close_button
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-message-bar .pi-board-message[role=alert] + button.pi-board-message__close[aria-label]', 1
    end
  end

  def test_the_filters_are_menus_with_checkboxes_in_one_toolbar
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-toolbar details.pi-menu#pi-lane-filter-teams input[type=checkbox][name=?]', 'teams[]', minimum: 1
      assert_select '.pi-board-toolbar select#pi-board-level option', 3
      assert_select '.pi-board-toolbar details.pi-menu summary', text: /Lines/
    end
  end

  def test_the_toolbar_has_the_focus_button_and_the_menu_for_capacity_and_spillovers
    with_backlog_board do |board|
      get :show, params: { project_id: board.project.id, pi: PiBoardBacklogBoard::PI }

      assert_select '.pi-board-toolbar button#pi-board-focus', 1
      assert_select '.pi-board-toolbar button.pi-side-open[aria-controls=pi-board-side]', 1 # PB-220: the panel button
      assert_select '.pi-board-toolbar .pi-menu--more a', 3
      assert_select '.pi-board-toolbar .pi-menu--more a[href$=?]', '/program_board/summary'
    end
  end
end
