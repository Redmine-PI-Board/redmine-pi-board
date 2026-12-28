# frozen_string_literal: true

require_relative '../support/pi_board_system_case'

# An open board follows changes made elsewhere: by polling, and with live updates over a websocket.
class BoardLiveUpdatesSystemTest < PiBoardSystemCase
  teardown do
    page.driver.browser.execute_cdp('Page.removeScriptToEvaluateOnNewDocument', identifier: @socket_watch) if @socket_watch
  end

  def test_the_board_polls_and_shows_a_change_made_in_redmine_without_reloading
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '2') do
        task = board.task(iteration: 1, team: 'Alpha')
        open_board(board)
        execute_script('window.piBoardSamePage = true')
        shown = find('.pi-board-updated time').text
        assert_match(/\d/, shown, 'the time of the last update')

        task.reload.update!(status: IssueStatus.find(2)) # a developer sets the status in Redmine

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name
        assert evaluate_script('window.piBoardSamePage'), 'the page was not reloaded'
        assert_not_equal shown, find('.pi-board-updated time').text
      end
    end
  end

  # A board nobody sees asks for nothing, and for what it missed as soon as it is seen again.
  def test_a_board_in_the_background_waits_until_it_is_seen
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '5') do
        task = board.task(iteration: 1, team: 'Alpha')
        open_board(board)
        show_page(false)
        task.reload.update!(status: IssueStatus.find(2))

        assert_equal 0, checks_within(6)
        show_page(true)

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name, wait: 1.5
      end
    end
  end

  # As when the user goes to another tab and comes back.
  def show_page(shown)
    execute_script("Object.defineProperty(document, 'hidden', { configurable: true, get: () => #{!shown} }); " \
                   "document.dispatchEvent(new Event('visibilitychange'))")
  end

  # How often a board asks for changes in this many seconds.
  def checks_within(seconds)
    count = 0
    counter = ActiveSupport::Notifications.subscribe('process_action.action_controller') { |event| count += 1 if event.payload[:action] == 'grid' }
    sleep seconds
    count
  ensure
    ActiveSupport::Notifications.unsubscribe(counter)
  end

  # Many changes, on a server that takes half a second to answer: three times as long until the next question.
  def test_a_board_waits_longer_for_a_server_that_answers_slowly
    with_backlog_board do |board|
      with_board_settings(board, 'refresh_interval' => '0') do
        open_board(board)
        execute_script(<<~JS)
          const { http } = window.PiBoard;
          const send = http.send;
          window.piBoardAsked = [];
          http.send = (...request) => {
            window.piBoardAsked.push(Date.now());
            return new Promise((answer) => { setTimeout(answer, 500); }).then(() => send(...request));
          };
          setInterval(() => window.PiBoard.refresh(), 50);
        JS
        sleep 5

        asked = evaluate_script('window.piBoardAsked')
        assert_operator asked.size, :>=, 2
        assert_operator asked.each_cons(2).map { |first, second| second - first }.min, :>=, 1990
      end
    end
  end

  # Keeps what arrives over the board's websocket in window.piBoardSocket; the first `failures`
  # connections fail before they open, as behind a proxy that does not pass websockets.
  def watch_websockets(failures: 0)
    @socket_watch = page.driver.browser.execute_cdp('Page.addScriptToEvaluateOnNewDocument', source: <<~JS)['identifier']
      (() => {
        const Real = window.WebSocket;
        const watch = window.piBoardSocket = { attempts: 0, messages: [] };
        window.WebSocket = function (url, protocols) {
          watch.attempts += 1;
          if (watch.attempts <= #{failures}) {
            const refused = { readyState: 3, protocol: '', close() {}, send() {} };
            setTimeout(() => refused.onclose && refused.onclose({ code: 1006 }), 10);
            return refused;
          }
          const socket = new Real(url, protocols);
          socket.addEventListener('message', (e) => watch.messages.push(JSON.parse(e.data)));
          return socket;
        };
        Object.assign(window.WebSocket, { CONNECTING: 0, OPEN: 1, CLOSING: 2, CLOSED: 3 });
      })();
    JS
  end

  def socket_messages = evaluate_script('window.piBoardSocket.messages')

  def subscribed?(wait: WAIT)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + wait
    until socket_messages.any? { |message| message['type'] == 'confirm_subscription' }
      return false if Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline

      sleep 0.2
    end
    true
  end

  def test_with_live_updates_a_change_in_redmine_reaches_the_board_at_once_and_says_only_that_it_changed
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '0') do # no polling
        task = board.task(subject: 'Secret plan', iteration: 1, team: 'Alpha')
        watch_websockets
        open_board(board)
        assert subscribed?, 'the board listens'

        task.reload.update!(status: IssueStatus.find(2))

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name
        from_channel = socket_messages.select { |message| message['identifier'] }.filter_map { |message| message['message'] }
        assert_equal [{ 'changed' => true }], from_channel.uniq
        assert_no_match(/\b#{task.id}\b/, from_channel.to_json)
        assert_no_match(/Secret plan/, socket_messages.to_json)
      end
    end
  end

  def test_a_board_that_is_told_of_changes_asks_only_now_and_then
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '2') do
        board.task(iteration: 1, team: 'Alpha')
        watch_websockets
        open_board(board)
        assert subscribed?, 'the board listens'
        sleep 1 # it asks once for what changed before it listened

        assert_equal 0, checks_within(5)
        execute_script('window.PiBoard.listen(false)') # as when the websocket is gone
        assert_operator checks_within(5), :>=, 2
      end
    end
  end

  # Action Cable's client tries again by itself after a pause of 6 to 12 seconds.
  def test_a_board_whose_websocket_fails_polls_without_an_error_and_reconnects
    with_backlog_board do |board|
      with_board_settings(board, 'live_updates' => '1', 'refresh_interval' => '2') do
        task = board.task(iteration: 1, team: 'Alpha')
        watch_websockets(failures: 1)
        open_board(board)

        task.reload.update!(status: IssueStatus.find(2))

        assert_selector "#pi-board .pi-card[data-issue-id='#{task.id}'] .pi-card__status", text: IssueStatus.find(2).name
        assert_operator evaluate_script('window.piBoardSocket.attempts'), :>=, 1, 'the first connection has failed'
        assert_no_selector '.pi-board-message', visible: true
        assert subscribed?(wait: 20), 'the board connects again'
        assert_operator evaluate_script('window.piBoardSocket.attempts'), :>=, 2
        assert_no_selector '.pi-board-message', visible: true
      end
    end
  end
end
