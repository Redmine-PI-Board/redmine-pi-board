# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# The side panel: its Task and Unplanned tabs, and when it is open.
class BoardSidePanelSystemTest < PiBoardSystemCase
  # Saving in the Task tab keeps the card open with the saved value, and closing the tab ends the
  # card's selection, frame and lines.
  def test_the_task_tab_stays_open_after_a_save_and_close_ends_the_selection
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread')
      open_board(board)

      card(task).find('.pi-card__subject').click
      assert_selector "#pi-board .pi-card--line-selected[data-issue-id='#{task.id}']"
      fill_in 'pi-panel-subject', with: 'Bake the rolls'
      click_button 'Save'
      assert_selector '#pi-board .pi-card__subject', text: 'Bake the rolls'
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the rolls'
      assert_selector '.pi-card-panel__message.notice[role=status]', text: 'Successful update.'

      # Saving again changes nothing: a hint, not an error.
      click_button 'Save'
      assert_selector '.pi-card-panel__message.warning[role=status]', text: 'Nothing was changed.'
      assert_no_selector '.pi-card-panel__message.error'

      find('.pi-card-panel__close').click
      assert_no_selector '#pi-side-tab-task'
      assert_no_selector '#pi-board .pi-card--line-selected'
    end
  end

  # The Unplanned tab leaves out features with nothing unplanned until the user asks for them,
  # and counts its cards also when there are none.
  def test_the_unplanned_tab_lists_features_with_nothing_unplanned_on_request
    with_backlog_board do |board|
      feature = board.feature(subject: 'Gipfeli app')
      open_board(board)

      find('#pi-side-tab-unplanned').click
      assert_selector '#pi-side-unplanned-count', text: '0'
      assert_no_selector "#pi-side-unplanned .pi-backlog__feature[data-feature-id='#{feature.id}']"
      check 'pi-side-all-features'
      assert_selector "#pi-side-unplanned .pi-backlog__feature[data-feature-id='#{feature.id}']"
    end
  end

  # In a window narrower than 1700 px the side panel starts closed, until the user opens it.
  def test_the_side_panel_starts_closed_in_a_narrow_window
    with_backlog_board do |board|
      board.task(iteration: 1, team: 'Alpha')
      page.driver.browser.execute_cdp('Network.clearBrowserCookies')
      log_user('admin', 'admin')
      execute_script('window.localStorage.clear()')
      visit "/projects/#{board.project.identifier}/program_board?pi=#{PiBoardBacklogBoard::PI}"

      assert_selector '.pi-side-open'
      assert_no_selector '#pi-board-side'
      find('.pi-side-open').click
      assert_selector '#pi-board-side'
      visit current_url
      assert_selector '#pi-board-side'
    end
  end

  # The PI backlog lives in the Unplanned tab of the side panel.
  def test_the_unplanned_tab_holds_the_backlog
    with_backlog_board do |board|
      loose = board.task(subject: 'Not planned yet')
      open_board(board)

      find('#pi-side-tab-unplanned').click
      assert_selector "#pi-side-unplanned #pi-backlog .pi-card[data-issue-id='#{loose.id}']"
      assert_selector '#pi-side-unplanned-count', text: '1'
      assert_no_selector '#pi-board #pi-backlog', visible: :all
    end
  end

  # The card opens in the Task tab of the side panel, which does not block the board; Close closes the tab.
  def test_a_click_on_a_card_opens_the_task_tab
    with_backlog_board do |board|
      task = board.task(iteration: 1, team: 'Alpha', subject: 'Bake the bread', estimate: 8)
      open_board(board)

      execute_script("document.querySelector(\".pi-card[data-issue-id='#{task.id}']\").dispatchEvent(new MouseEvent('click', { bubbles: true }))")
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      assert_field 'pi-panel-subject', with: 'Bake the bread'

      find('.pi-card-panel__close').click
      assert_no_selector '#pi-side-tab-task'

      # Escape closes the tab as well.
      execute_script("document.querySelector(\".pi-card[data-issue-id='#{task.id}']\").dispatchEvent(new MouseEvent('click', { bubbles: true }))")
      assert_selector '#pi-side-tab-task[aria-selected="true"]'
      find('body').send_keys(:escape)
      assert_no_selector '#pi-side-tab-task'
    end
  end
end
