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
