# frozen_string_literal: true

require_relative '../../../../test/application_system_test_case'
require_relative 'pi_board_backlog_board'
require_relative 'pi_board_capybara_chrome'

# What the browser tests in test/system share: a board with a backlog, opening
# it as a user, and what a user does on it. Each file there tests one feature and
# is named like its tests in test/functional, with "_system" before "_test".
class PiBoardSystemCase < ApplicationSystemTestCase
  include PiBoardBacklogSupport

  PASSWORD = 'pi-board-system-test'

  # The shared runners of the pipeline are slower than a laptop: a save that
  # reloads part of the page can take longer than Capybara's default 2 seconds.
  WAIT = 5

  setup do
    @default_wait = Capybara.default_max_wait_time
    Capybara.default_max_wait_time = WAIT
  end

  teardown { Capybara.default_max_wait_time = @default_wait }

  def open_board(board, user: User.find(1), **params)
    user.update!(password: PASSWORD, password_confirmation: PASSWORD) unless user.admin?
    # A session left from the test before would skip the login: clearing the
    # browser between tests does not work on every Chrome version (CI, Chromium 156).
    page.driver.browser.execute_cdp('Network.clearBrowserCookies')
    log_user(user.login, user.admin? ? 'admin' : PASSWORD)
    execute_script('window.localStorage.clear()') # the board keeps collapsed rows and choices there
    visit "/projects/#{board.project.identifier}/program_board?#{{ pi: PiBoardBacklogBoard::PI }.merge(params).to_query}"
    assert_selector '#pi-board .pi-board__corner'
    # The test window (1024 px) is narrower than the width at which the side panel starts open.
    find('.pi-side-open').click unless has_css?('#pi-board-side', wait: 0)
  end

  def card(task) = find("#pi-board .pi-card[data-issue-id='#{task.id}']")

  def refresh
    find('.pi-board-refresh').click
  end

  # Moves a card onto a cell as a drag and drop by the user would (HTML5 drag events).
  def drag(task, cell_selector)
    execute_script(<<~JS, card(task), find(cell_selector))
      const [card, cell] = arguments;
      const data = new DataTransfer();
      const fire = (target, type) => target.dispatchEvent(new DragEvent(type, {
        bubbles: true, cancelable: true, dataTransfer: data, clientY: cell.getBoundingClientRect().bottom - 2 }));
      fire(card, 'dragstart'); fire(cell, 'dragover'); fire(cell, 'drop'); fire(card, 'dragend');
    JS
  end

  # Waits a moment for a value the page saves in the background.
  def wait_for
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    loop do
      value = yield
      return value if value || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.1
    end
  end
end
