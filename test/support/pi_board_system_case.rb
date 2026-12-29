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

  # The shared runners of the pipeline are slower than a laptop, some of them
  # much slower, and the tests run with several browsers at once: there a save
  # that reloads part of the page has taken longer than 20 seconds. A test that
  # passes does not wait any longer because of this.
  WAIT = 60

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

  # As when Redmine's session has ended: the server does not know it any more. Taking only the cookie away is not enough,
  # as the answer to a request that is on its way brings it back.
  def end_login
    Rails.application.config.stubs(:redmine_verify_sessions).returns(true) # as in production
    Token.where(action: 'session').delete_all
  end

  def card(task) = find("#pi-board .pi-card[data-issue-id='#{task.id}']")

  def refresh
    find('.pi-board-refresh').click
  end

  # As when the user goes to another tab and comes back.
  def show_page(shown)
    execute_script("Object.defineProperty(document, 'hidden', { configurable: true, get: () => #{!shown} }); " \
                   "document.dispatchEvent(new Event('visibilitychange'))")
  end

  # The cell of a team in an iteration (a Version) in the Teams view, and of a person (nil: nobody) in the People view.
  def cell(team, version) = ".pi-cell:not(.pi-cell--lane)[data-team-id='#{team}'][data-iteration-id='#{version.id}']"
  def lane_cell(person, version) = ".pi-cell--lane[data-assignee-id='#{person&.id}'][data-iteration-id='#{version.id}']"

  # Moves a card (a task, or the element of any card or feature) onto a target (a selector or an element) as a drag
  # and drop by the user would (HTML5 drag events). The pointer is at the lower edge of the target, or x and y px
  # from the upper left corner of the element `near`, for instance a card to drop before.
  # A board that redraws between finding the elements and the drag (the refresh after a save before) makes them
  # stale: they are found again.
  def drag(card, target, near: nil, x: 2, y: 2)
    attempts = 0
    begin
      drag_now(card.is_a?(Issue) ? card(card) : card, target.is_a?(String) ? find(target) : target, near, x, y)
    rescue Selenium::WebDriver::Error::StaleElementReferenceError
      raise if (attempts += 1) > 2

      retry
    end
  end

  def drag_now(card, target, near, x, y)
    execute_script(<<~JS, card, target, near, x, y)
      const [card, target, near, x, y] = arguments;
      const box = (near || target).getBoundingClientRect();
      const point = near ? { clientX: box.left + x, clientY: box.top + y } : { clientY: box.bottom - 2 };
      const data = new DataTransfer();
      const fire = (node, type) => node.dispatchEvent(new DragEvent(type, { bubbles: true, cancelable: true, dataTransfer: data, ...point }));
      fire(card, 'dragstart'); fire(target, 'dragover'); fire(target, 'drop'); fire(card, 'dragend');
    JS
  end

  # What a request gets that Redmine does not answer: the network is down.
  NO_ANSWER = "Promise.reject(new TypeError('offline'))"

  # Requests of the page with this in their address (a method and a path such as "GET /tasks") get this answer, a
  # promise in JavaScript, instead of one of Redmine; without one, Redmine answers again.
  def answer(request, with: nil)
    execute_script(<<~JS, request)
      window.piBoardFetch ||= window.fetch;
      const [request] = arguments;
      window.fetch = (url, options = {}) => #{"`${options.method || 'GET'} ${url}`.includes(request) ? #{with} :" if with} window.piBoardFetch(url, options);
    JS
  end

  # An answer with this status and text.
  def response(status, text = '') = "Promise.resolve(new Response(#{text.to_json}, { status: #{status} }))"

  # A value (JavaScript, by default the number of the issue) of each visible element with this selector, top to bottom.
  # Read in one step: Capybara reads one element after the other, and if the board replaces them meanwhile, it waits for
  # the old ones until the time is up and leaves them out.
  def read_list(selector, value = 'Number(node.dataset.issueId)')
    evaluate_script("[...document.querySelectorAll(arguments[0])].filter((node) => node.checkVisibility()).map((node) => #{value})", selector)
  end

  # The size or place of an element (a side of its bounding box) and a computed style, in px or as the browser writes it.
  def box(node, side = 'height') = node.evaluate_script("this.getBoundingClientRect().#{side}")
  def style(node, property) = node.evaluate_script("getComputedStyle(this).getPropertyValue('#{property}')")

  # The colour and the lengths of an element's box-shadow, whichever order the browser writes them in.
  def shadow(node)
    value = style(node, 'box-shadow')
    colour = value[/rgba?\([^)]*\)/]
    [colour, value.sub(colour.to_s, '').split]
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
